# frozen_string_literal: true

require "cgi/escape"
require "erb"
require "json"
require "yaml"

module Rdocpress
  # Pages built from data and settings, as Jekyll builds them with Liquid: a
  # Markdown page whose settings say erb: true is rendered with ERB before
  # RDoc reads it.
  #
  #   pages:
  #     docs/sponsors.md: { erb: true }
  #
  # The page sees what a Jekyll page sees, with the same dotted names:
  #
  # site::    the settings: site.title, site.models.default_chat
  # data::    the YAML and JSON files in the data_dir setting (_data by
  #           default), by name: data.sponsors for _data/sponsors.yml, with a
  #           folder's files nested under its name
  # version:: the version being built (id, kind, title, release), or nil
  #           outside a versioned build
  # include:: include "matrix.html", compact: true renders the ERB file
  #           _includes/matrix.html (the includes_dir setting) with these
  #           values as include.compact
  # h::       escapes HTML
  #
  #   <% data.sponsors.each do |sponsor| -%>
  #   - [<%= h sponsor.name %>](<%= sponsor.url %>)
  #   <% end -%>
  #
  # <%% writes a literal <%, for ERB shown in code blocks.
  module ErbPages
    module_function

    # The files in the data_dir setting, from the folder rdoc runs in.
    def data(config)
      folder = File.expand_path(config["data_dir"] || "_data", config.base_dir)
      (@data ||= {})[folder] ||= read_folder(folder)
    end

    def read_folder(folder)
      return {} unless File.directory?(folder)

      Dir.children(folder).sort.each_with_object({}) do |entry, data|
        path = File.join(folder, entry)
        if File.directory?(path)
          data[entry] = read_folder(path)
        elsif (value = read_file(path)) != :skip
          data[File.basename(entry, ".*")] = value
        end
      end
    end

    def read_file(path)
      case File.extname(path)
      when ".json" then JSON.parse(File.read(path))
      when ".yml", ".yaml" then YAML.safe_load_file(path, aliases: true, permitted_classes: [Date, Time])
      else :skip
      end
    end

    # The version rdocpress build is documenting, from RDOCPRESS_VERSION.
    def version
      value = ENV.fetch("RDOCPRESS_VERSION", nil)
      value && JSON.parse(value)
    rescue JSON::ParserError
      nil
    end

    def render(source, file:, config:)
      Context.new(config, data(config), version).render(source, file)
    end

    # A hash or array whose keys read as methods too, as Liquid reads them:
    # <tt>site.models.default_chat</tt> is <tt>site["models"]["default_chat"]</tt>. A missing
    # key is nil.
    def wrap(value)
      case value
      when Hash then Drop.new(value)
      when Array then value.map { |item| wrap(item) }
      else value
      end
    end

    # A hash read as Liquid reads one: every name is a key, so data whose
    # keys are count, first or method read as the data, not as Ruby's
    # methods. [] works too, and each, size, empty?, key? and to_h.
    class Drop < BasicObject
      def initialize(hash)
        @hash = hash
      end

      def [](key) = ErbPages.wrap(@hash[key.to_s])
      def key?(key) = @hash.key?(key.to_s)
      def each(&block) = @hash.each { |key, value| block.call(key, ErbPages.wrap(value)) }
      def to_h = @hash
      def to_s = @hash.to_s
      def inspect = "#<Drop #{@hash.inspect}>"
      def size = @hash.size
      def empty? = @hash.empty?
      def nil? = false

      def method_missing(name, *args)
        ::Kernel.raise ::NoMethodError, "undefined method #{name} for a data hash" unless args.empty? && name.match?(/\A\w+\z/)

        self[name]
      end

      def respond_to_missing?(name, _include_private = false) = name.match?(/\A\w+\z/)
    end

    # What a page's ERB sees: site, data, version, include and h.
    class Context
      attr_reader :site, :data, :version

      def initialize(config, data, version, params = {})
        @config = config
        @site = ErbPages.wrap(config.data)
        @data = ErbPages.wrap(data)
        @version = ErbPages.wrap(version)
        @params = ErbPages.wrap(params.transform_keys(&:to_s))
      end

      def render(source, file)
        template = ERB.new(source, trim_mode: "-")
        template.filename = file
        template.result(binding)
      end

      def h(value) = CGI.escapeHTML(value.to_s)

      # include "name.html", key: value renders _includes/name.html; inside
      # it, include.key is the value given.
      def include(name = nil, **params)
        return @params if name.nil?

        folder = File.expand_path(@config["includes_dir"] || "_includes", @config.base_dir)
        path = File.join(folder, name)
        raise ArgumentError, "No include #{name} in #{folder}" unless File.file?(path)

        Context.new(@config, @data.to_h, @version&.to_h, params).render(File.read(path), path)
      end
    end

    # Reads a page set to erb: true as the Markdown its ERB renders.
    class Parser < ::RDoc::Parser::Markdown
      parse_files_matching(/\.(md|markdown)\z/)

      def initialize(top_level, content, options, stats)
        path = options.respond_to?(:rdocpress_config) ? options.rdocpress_config : nil
        config = Config.load(path, base_dir: options.root.to_s)
        if config.page(top_level.relative_name)["erb"] == true
          content = ErbPages.render(content, file: top_level.absolute_name, config: config)
        end
        super
      end
    end
  end
end
