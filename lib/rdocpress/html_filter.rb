# frozen_string_literal: true

require "nokogiri"
require "cgi/escape"

module Rdocpress
  # Reshapes the HTML RDoc renders for a comment or page into the markup the
  # VitePress styles expect: Rouge-highlighted code blocks with titles and
  # links, custom blocks, and plain headings.
  class HtmlFilter
    ALERTS = {
      "NOTE" => "note", "TIP" => "tip", "IMPORTANT" => "important",
      "WARNING" => "warning", "CAUTION" => "caution"
    }.freeze
    CONTAINERS = %w[info note tip important warning danger caution details].freeze
    TITLE_LINE = /\A\s*(?:title=(?<quote>["'])(?<title>[^"']+)\k<quote>|\[(?<bracket>[\w.\/@~+-]*[.\/][\w.\/@~+-]*)\])\s*\z/

    def initialize(store:, context: nil, from_path: "")
      @store = store
      @context = context
      @from_path = from_path
    end

    def call(html)
      return "" if html.nil? || html.strip.empty?

      fragment = Nokogiri::HTML5.fragment(html)
      plain_headings(fragment)
      tight_lists(fragment)
      code_blocks(fragment)
      alerts(fragment)
      containers(fragment)
      fragment.to_html
    end

    # A method's own source, highlighted and linked, with self known.
    def source(text, self_type: nil, language: "ruby")
      language = Highlighter.language_for(language, text)
      code = code_block(text, language, nil, self_type: self_type)
      code.to_html
    end

    private

    # RDoc wraps each heading's text in a link to itself, and links names in
    # it to their pages. The theme adds its own anchor, and a heading reads
    # better without links, so keep only the text.
    def plain_headings(fragment)
      fragment.css("h1, h2, h3, h4, h5, h6").each do |heading|
        heading.css("a").each do |anchor|
          anchor.replace(anchor.children)
        end
        heading.css("code").each do |code|
          code.replace(code.children) if heading.children.length == 1
        end
      end
    end

    # RDoc puts each list item's text in a paragraph. An item that is one
    # paragraph shows as plain text, the way Markdown renders tight lists.
    def tight_lists(fragment)
      fragment.css("li").each do |item|
        children = item.children.reject { |node| node.text? && node.text.strip.empty? }
        next unless children.length == 1 && children.first.name == "p"

        children.first.replace(children.first.children)
      end
    end

    def code_blocks(fragment)
      fragment.css("pre").each do |pre|
        next if pre.ancestors.any? { |node| node.element? && node["class"].to_s.include?("highlighter-rouge") }

        text = pre.text.sub(/\n+\z/, "")
        language = pre["class"].to_s.split.first
        title = nil
        first_line, rest = text.split("\n", 2)
        if language && (match = TITLE_LINE.match(first_line.to_s))
          title = match[:title] || match[:bracket]
          text = rest.to_s
        end
        written = language
        language = Highlighter.language_for(language, text)
        title ||= pre["data-title"]
        block = code_block(text, language, title, label: written)
        # Classes and data attributes written on a <pre> in raw HTML.
        extra = pre["class"].to_s.split.drop(1)
        block["class"] = ([block["class"]] + extra).join(" ") unless extra.empty?
        pre.attribute_nodes.each do |attribute|
          next unless attribute.name.start_with?("data-") && attribute.name != "data-title"

          block[attribute.name] = attribute.value
        end
        pre.replace(block)
      end
    end

    # +label+ is the language as the author wrote it, which the block shows.
    def code_block(text, language, title, self_type: nil, label: nil)
      document = Nokogiri::HTML5.fragment("")
      css_language = label.to_s.match?(/\A[\w+#-]+\z/) ? label : (language == "plaintext" ? "text" : language)
      html = +%(<div class="language-#{CGI.escapeHTML(css_language)} highlighter-rouge")
      html << %( data-title="#{CGI.escapeHTML(title)}") if title
      html << %(><div class="highlight"><pre class="highlight"><code>)
      html << Highlighter.highlight(text, language)
      html << "</code></pre></div></div>"
      block = Nokogiri::HTML5.fragment(html).children.first
      if language == "ruby"
        CodeLinker.new(store: @store, context: @context, from_path: @from_path, self_type: self_type)
                  .link(block.at_css("code"), text)
      end
      document.add_child(block)
      block
    end

    def alerts(fragment)
      fragment.css("blockquote").each do |quote|
        first = quote.element_children.first
        next unless first&.name == "p"

        text_node = first.children.first
        next unless text_node&.text?

        match = text_node.content.match(/\A\s*\[!(#{ALERTS.keys.join('|')})\]\s*/i)
        next unless match

        kind = ALERTS.fetch(match[1].upcase)
        text_node.content = text_node.content.sub(match[0], "")
        first.remove if first.text.strip.empty? && first.element_children.empty?
        quote.replace(custom_block(fragment, kind, nil, quote.children))
      end
    end

    # ::: tip Optional title
    #
    # Content, in as many blocks as it needs.
    #
    # :::
    def containers(fragment)
      fragment.css("p").each do |opener|
        next unless opener.parent
        next unless (match = opener.text.strip.match(/\A:::\s*(#{CONTAINERS.join('|')})\b\s*(.*)\z/m))

        kind = match[1]
        rest = match[2].strip
        if rest.end_with?(":::")
          # The whole container sat in one paragraph.
          body = Nokogiri::HTML5.fragment("<p>#{CGI.escapeHTML(rest.delete_suffix(':::').strip)}</p>")
          opener.replace(custom_block(fragment, kind, nil, body.children))
          next
        end

        closer = opener.next_element
        content = []
        while closer && !(closer.name == "p" && closer.text.strip == ":::")
          content << closer
          closer = closer.next_element
        end
        next unless closer

        title = rest.empty? ? nil : rest
        content.each(&:unlink)
        block = custom_block(fragment, kind, title, content)
        closer.remove
        opener.replace(block)
      end
    end

    def custom_block(fragment, kind, title, children)
      title ||= kind == "details" ? "Details" : kind.upcase
      if kind == "details"
        block = fragment.document.create_element("details", class: "details custom-block")
        summary = fragment.document.create_element("summary")
        summary.content = title
        block.add_child(summary)
      else
        block = fragment.document.create_element("div", class: "#{kind} custom-block")
        heading = fragment.document.create_element("p", class: "custom-block-title")
        heading.content = title
        block.add_child(heading)
      end
      Array(children).to_a.each { |child| block.add_child(child) }
      block
    end
  end
end
