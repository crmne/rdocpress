# frozen_string_literal: true

require "prism"
require "set"

module Rdocpress
  # Turns names in highlighted Ruby code into links to their documentation.
  #
  # It reads Rouge's tokens and links:
  #
  # * constants and constant paths, resolved the way Ruby would from the
  #   code object the example belongs to (RubyLLM::Chat, Chat, ::Chat);
  # * methods called on a constant (RubyLLM.chat, Chat.new);
  # * methods called on what those return, when the method's RBS signature
  #   (inline #: comments or sig/ files) names its return type;
  # * methods called on local variables assigned from such calls
  #   (chat = RubyLLM.chat; chat.ask);
  # * in a method's source, methods called on self, explicitly or not.
  #
  # Anything it cannot resolve stays plain text: it never guesses between
  # two classes that define a method of the same name.
  class CodeLinker
    Type = Struct.new(:mod, :singleton)

    CONSTANT_CLASSES = %w[no nc nn].freeze
    IDENTIFIER_CLASSES = %w[n nv vi].freeze
    METHOD_CLASSES = %w[nf].freeze
    TYPE_PATTERN = /\A:{0,2}[A-Z]\w*(?:::[A-Z]\w*)*\z/

    Token = Struct.new(:node, :klass, :text) do
      def blank?
        text.strip.empty?
      end

      def classes
        klass.to_s.split
      end

      def constant?
        (classes & CONSTANT_CLASSES).any?
      end

      def identifier?
        (classes & IDENTIFIER_CLASSES).any?
      end

      def method_name?
        (classes & METHOD_CLASSES).any?
      end

      def keyword?(word = nil)
        classes.include?("k") && (word.nil? || text == word)
      end

      def operator?(value = nil)
        classes.include?("o") && (value.nil? || text == value)
      end

      def punctuation?
        classes.include?("p")
      end
    end

    # +context+ is the class, module or file the code belongs to; constants
    # resolve from it. +from_path+ is the page the code appears on, for
    # relative links. +self_type+, for a method's own source, is the object
    # that method runs on.
    def initialize(store:, context: nil, from_path: "", self_type: nil)
      @store = store
      @context = context
      @from_path = from_path
      @self_type = self_type
    end

    def link(code_node, source)
      tokens = code_node.children.map do |node|
        Token.new(node, node.element? ? node["class"] : nil, node.text)
      end
      @locals = local_names(source)
      walk(tokens)
    end

    private

    def walk(tokens)
      significant = tokens.each_index.reject { |index| tokens[index].blank? }
      types = {}
      cur = nil
      dot_receiver = nil
      after_dot = false
      stack = []
      assign_target = nil
      position = 0

      while position < significant.length
        index = significant[position]
        token = tokens[index]
        next_token = significant[position + 1] && tokens[significant[position + 1]]

        if statement_break?(tokens, significant, position, stack)
          types[assign_target] = cur if assign_target && cur
          assign_target = nil
        end

        if token.constant?
          leading = previous_is_leading_scope?(tokens, significant, position)
          path_positions = [position]
          while (op = significant[path_positions.last + 1]) && tokens[op].operator?("::") &&
                (name_index = significant[path_positions.last + 2]) && tokens[name_index].constant?
            path_positions << (path_positions.last + 2)
          end
          cur = link_constant_path(path_positions.map { |pos| tokens[significant[pos]] }, leading)
          after_dot = false
          position = path_positions.last + 1
          next
        elsif token.method_name? && after_dot
          cur = link_method(token, dot_receiver)
          after_dot = false
        elsif token.identifier? && !after_dot
          name = token.text
          if next_token&.operator?("=")
            assign_target = name
            cur = nil
          elsif types.key?(name)
            cur = types[name]
          elsif (named = named_after_context(name))
            cur = named
          elsif @self_type && !@locals.include?(name) && name.match?(/\A[a-z_]\w*[?!]?\z/)
            cur = link_method(token, @self_type)
          else
            cur = nil
          end
          after_dot = false
        elsif token.keyword?("self")
          cur = @self_type
          after_dot = false
        elsif token.punctuation? || token.operator?("&.")
          token.text.each_char do |char|
            case char
            when "(", "[", "{"
              stack.push(cur)
              cur = nil
              after_dot = false
            when ")", "}"
              cur = stack.pop
              after_dot = false
            when "]"
              stack.pop
              cur = nil
              after_dot = false
            when "."
              dot_receiver = cur
              after_dot = true
            when "&"
              nil
            else
              cur = nil
              after_dot = false
            end
          end
        else
          cur = nil
          after_dot = false
        end

        position += 1
      end
    end

    # A new line (or ;) at the top level ends a statement, unless the next
    # line continues a method chain.
    def statement_break?(tokens, significant, position, stack)
      return false unless stack.empty?
      return false if position.zero?

      between = tokens[(significant[position - 1] + 1)...significant[position]]
      newline = between.any? { |token| token.text.include?("\n") }
      semicolon = tokens[significant[position - 1]].text.end_with?(";")
      return false unless newline || semicolon

      !tokens[significant[position]].text.start_with?(".", "&.")
    end

    def previous_is_leading_scope?(tokens, significant, position)
      return false if position.zero?

      previous = tokens[significant[position - 1]]
      return false unless previous.operator?("::")

      before = position > 1 ? tokens[significant[position - 2]] : nil
      !(before && (before.constant? || before.identifier? || before.text.end_with?(")")))
    end

    def link_constant_path(path_tokens, leading)
      mod = nil
      path_tokens.each_with_index do |token, i|
        name = token.text
        if i.zero?
          mod = leading ? @store.find_class_or_module(name) : lookup_first(name)
          link_node(token, mod) if mod
        else
          found = mod && @store.find_class_or_module("#{mod.full_name}::#{name}")
          if found
            link_node(token, found)
            mod = found
          else
            constant = mod&.constants&.find { |const| const.name == name }
            link_node(token, constant) if constant
            return nil
          end
        end
        return nil unless mod
      end
      mod ? Type.new(mod, true) : nil
    end

    # In a class's own examples, a variable named after the class (chat in
    # Chat's docs) stands for an instance of it, unless the code assigns it.
    def named_after_context(name)
      return nil unless @context.is_a?(RDoc::ClassModule)
      return nil if @locals.include?(name)
      return nil unless name == snake_case(@context.name)

      Type.new(@context, false)
    end

    def snake_case(name)
      name.gsub(/([A-Z]+)([A-Z][a-z])/, '\\1_\\2').gsub(/([a-z\d])([A-Z])/, '\\1_\\2').downcase
    end

    def lookup_first(name)
      if @context.respond_to?(:find_symbol_module) && !@context.is_a?(RDoc::TopLevel)
        found = @context.find_symbol_module(name)
        return found if found.is_a?(RDoc::ClassModule)

        constant = lexical_constant(name)
        return constant if constant
      end

      found = @store.find_class_or_module(name)
      return found if found

      candidates = unqualified_index[name]
      candidates&.one? ? candidates.first : nil
    end

    def lexical_constant(name)
      scope = @context
      while scope.is_a?(RDoc::ClassModule)
        constant = scope.constants.find { |const| const.name == name }
        return nil if constant # a value, not a namespace: nothing to chain on
        scope = scope.parent
      end
      nil
    end

    def unqualified_index
      @unqualified_index ||= @store.all_classes_and_modules.group_by(&:name)
    end

    def link_method(token, receiver)
      return nil unless receiver&.mod

      name = token.text
      method = find_method(receiver.mod, name, receiver.singleton)
      if method
        link_node(token, method)
        return return_type(method, receiver)
      end

      return Type.new(receiver.mod, false) if name == "new" && receiver.singleton

      nil
    end

    def find_method(mod, name, singleton)
      each_ancestor(mod) do |ancestor|
        method = ancestor.find_method(name, singleton)
        return method if method

        unless singleton
          attribute = ancestor.attributes.find do |attr|
            !attr.singleton && (attr.name == name || "#{attr.name}=" == name)
          end
          return attribute if attribute
        end
      end

      if singleton
        mod.extends.each do |extend|
          extended = extend.module
          next unless extended.is_a?(RDoc::ClassModule)

          method = find_method(extended, name, false)
          return method if method
        end
      end

      nil
    end

    def each_ancestor(mod, seen = Set.new, &block)
      return if mod.nil? || seen.include?(mod.full_name)

      seen << mod.full_name
      yield mod
      mod.ancestors.each do |ancestor|
        each_ancestor(ancestor, seen, &block) if ancestor.is_a?(RDoc::ClassModule)
      end
    end

    def return_type(method, receiver)
      return Type.new(receiver.mod, false) if method.name == "new" && method.singleton

      lines = method.respond_to?(:type_signature_lines) && method.type_signature_lines
      lines ||= @store.rbs_signature_for(method) if @store.respond_to?(:rbs_signature_for)
      return inferred_return_type(method, receiver) unless lines

      signature = Array(lines).join(" ")
      returned = signature.split("->").last.to_s.strip
      returned = returned.sub(/\[.*\z/, "").sub(/\?\z/, "").strip
      return nil if returned.empty?

      case returned
      when "self" then receiver
      when "instance" then Type.new(receiver.mod, false)
      when TYPE_PATTERN
        mod = resolve_type_name(returned, method.parent)
        mod ? Type.new(mod, false) : nil
      end
    end

    # Without a signature, read what the method's source returns, when its
    # last expression says so plainly: self, or SomeClass.new(...).
    def inferred_return_type(method, receiver)
      source = method.respond_to?(:tokens_to_s) ? method.tokens_to_s : nil
      return nil if source.nil? || source.empty?

      result = Prism.parse(source)
      definition = result.value.statements&.body&.first
      return nil unless definition.is_a?(Prism::DefNode)

      body = definition.body
      last = body.is_a?(Prism::StatementsNode) ? body.body.last : body
      last = last.arguments&.arguments&.first if last.is_a?(Prism::ReturnNode) && last.arguments&.arguments&.one?

      case last
      when Prism::SelfNode
        receiver
      when Prism::CallNode
        return nil unless last.name == :new
        return nil unless last.receiver.is_a?(Prism::ConstantReadNode) || last.receiver.is_a?(Prism::ConstantPathNode)

        mod = resolve_type_name(last.receiver.slice, method.parent)
        mod.is_a?(RDoc::ClassModule) ? Type.new(mod, false) : nil
      end
    rescue StandardError
      nil
    end

    def resolve_type_name(name, from)
      name = name.delete_prefix("::")
      found = @store.find_class_or_module(name)
      return found if found
      return from.find_symbol_module(name) if from.respond_to?(:find_symbol_module)

      nil
    end

    def link_node(token, target)
      return unless target.respond_to?(:display?) && target.display?
      return unless target.respond_to?(:path) && target.path

      path = target.path
      href = RDoc::Markup::ToHtml.gen_relative_url(@from_path, path.sub(/#.*\z/, ""))
      href = "" if href == File.basename(@from_path) && path.include?("#")
      href += path[/#.*\z/].to_s

      link = token.node.document.create_element("a", href: href, class: "rp-code-link")
      link["title"] = title_for(target)
      link.content = token.text
      if token.node.element?
        token.node.children.each(&:remove)
        token.node.add_child(link)
      else
        token.node.replace(link)
      end
    end

    def title_for(target)
      case target
      when RDoc::MethodAttr
        "#{target.parent.full_name}#{target.singleton ? '.' : '#'}#{target.name}"
      when RDoc::Constant
        "#{target.parent.full_name}::#{target.name}"
      else
        target.full_name
      end
    end

    # Local variables and parameters, which shadow methods on self.
    def local_names(source)
      names = Set.new
      result = Prism.parse(source.to_s)
      queue = [result.value]
      until queue.empty?
        node = queue.shift
        next unless node

        if node.respond_to?(:name) && node.class.name.match?(/(LocalVariable(Write|Target|OperatorWrite|AndWrite|OrWrite)|Parameter)Node\z/)
          names << node.name.to_s if node.name
        end
        queue.concat(node.compact_child_nodes)
      end
      names
    rescue StandardError
      Set.new
    end
  end
end
