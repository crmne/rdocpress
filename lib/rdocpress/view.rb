# frozen_string_literal: true

require "erb"
require "cgi/escape"

module Rdocpress
  # Renders one page. Templates are ERB files in templates/, evaluated with
  # this object's binding.
  class View
    TEMPLATES = File.join(ROOT, "templates")

    attr_reader :generator, :page, :config

    def initialize(generator, page)
      @generator = generator
      @page = page
      @config = generator.config
      @store = generator.store
    end

    def render_page
      render("layout")
    end

    def render(name, **locals)
      @template_cache ||= {}
      template = (self.class.templates[name] ||= ERB.new(File.read(File.join(TEMPLATES, "#{name}.erb")),
                                                         trim_mode: "-"))
      template.filename = File.join(TEMPLATES, "#{name}.erb")
      bind = binding
      locals.each { |key, value| bind.local_variable_set(key, value) }
      template.result(bind)
    end

    def self.templates
      @templates ||= {}
    end

    def h(value)
      CGI.escapeHTML(value.to_s)
    end

    # Path back to the documentation root from this page.
    def rel_prefix
      depth = page.path.count("/")
      depth.zero? ? "" : "../" * depth
    end

    # This page's address from the docs root, as links to it show it.
    def page_url
      url = page.url(folders: generator.paths.folders?)
      url == "index.html" ? "" : url
    end

    def asset(path)
      "#{rel_prefix}assets/#{path}"
    end

    # A link from this page to +target+: a page path inside the docs, or any
    # absolute URL.
    def url(target)
      return "#" if target.nil? || target.to_s.empty?
      return target if target.to_s.match?(%r{\A([a-z][a-z0-9+.-]*:|//|#)}i)

      target = target.to_s.delete_prefix("/")
      target = "index.html" if target.empty?
      "#{rel_prefix}#{target}"
    end

    def home?
      page.kind == :home
    end

    def sidebar?
      !home? && !full_width?
    end

    # A page shown on its own, without sidebar or outline.
    def full_width?
      page.full_width == true
    end

    def title
      page.kind == :home || page.title == generator.title ? generator.title : "#{page.title} | #{generator.title}"
    end

    def description
      @config["description"]
    end

    def filter
      @filter ||= HtmlFilter.new(store: @store, context: filter_context, from_path: page.path)
    end

    def filter_context
      page.kind == :class ? page.object : nil
    end

    def filtered(html, context: filter_context)
      HtmlFilter.new(store: @store, context: context, from_path: page.path).call(html)
    end

    # The page's own HTML body, inside .vp-doc.
    def content
      case page.kind
      when :text then filtered(page.object.description)
      when :class then render("class", klass: page.object)
      when :home then page.object ? filtered(page.object.description) : ""
      end
    end

    def edit_link
      pattern = @config.edit_link_pattern
      return nil unless pattern && page.edit_path

      pattern.gsub(":path", page.edit_path)
    end

    def source_link(code_object)
      pattern = @config.source_link_pattern
      file = code_object.respond_to?(:file) ? code_object.file : nil
      return nil unless pattern && file && code_object.line

      pattern.gsub(":path", file.relative_name).gsub(":line", code_object.line.to_s)
    end

    def last_updated
      generator.last_updated(page.edit_path)
    end

    def pager
      order = generator.pages_in_order
      current = order.index(page.path)
      return [nil, nil] unless current

      previous_path = current.positive? ? order[current - 1] : nil
      next_path = order[current + 1]
      [previous_path, next_path].map { |path| path && [path, page_label(path)] }
    end

    def page_label(path)
      @labels ||= begin
        labels = {}
        walk = lambda do |nodes|
          nodes.each do |node|
            labels[node[:path]] ||= node[:title] if node[:path]
            walk.call(node[:children]) if node[:children]
          end
        end
        generator.sidebar_groups.each { |group| walk.call(group[:items]) }
        labels
      end
      @labels[path] || path
    end

    def active?(node)
      node[:path] == page.path
    end

    def contains_active?(node)
      active?(node) || Array(node[:children]).any? { |child| contains_active?(child) }
    end

    def nav_active?(item)
      collections = Array(item["collections"])
      return true if collections.include?(page.collection)

      link = item["link"] || item["url"]
      link && link.delete_prefix("/") == page.path
    end

    # The page as Markdown, for Copy page, View as Markdown and llms.txt.
    def markdown
      case page.kind
      when :text then text_markdown(page.object)
      when :class then class_markdown(page.object)
      when :home then page.object ? text_markdown(page.object) : nil
      end
    end

    def markdown_url
      url(generator.markdown_path(page.path))
    end

    def text_markdown(file)
      path = file.absolute_name
      if path && File.extname(path).match?(/\A\.(md|markdown)\z/i) && File.file?(path)
        return File.read(path)
      end

      file.comment.parse.accept(RDoc::Markup::ToMarkdown.new)
    rescue StandardError
      nil
    end

    def comment_markdown(code_object)
      comment = code_object.comment
      return "" if comment.nil? || (comment.respond_to?(:empty?) && comment.empty?)

      document = comment.respond_to?(:parse) ? comment.parse : RDoc::Markup::Document.new
      document.accept(RDoc::Markup::ToMarkdown.new).strip
    rescue StandardError
      ""
    end

    def class_markdown(klass)
      out = +"# #{klass.type} #{klass.full_name}\n\n"
      out << "Inherits from `#{superclass_name(klass)}`.\n\n" if superclass_name(klass)
      body = comment_markdown(klass)
      out << body << "\n\n" unless body.empty?
      constants = klass.constants.select(&:display?)
      unless constants.empty?
        out << "## Constants\n\n"
        constants.each { |const| out << "### #{const.name}\n\n#{comment_markdown(const)}\n\n" }
      end
      attributes = klass.attributes.select(&:display?)
      unless attributes.empty?
        out << "## Attributes\n\n"
        attributes.each { |attr| out << "### #{attr.name} [#{attr.rw}]\n\n#{comment_markdown(attr)}\n\n" }
      end
      method_groups(klass).each do |heading, _id, methods|
        out << "## #{heading}\n\n"
        methods.each do |method|
          out << "### #{method_label(method)}\n\n```ruby\n#{signature_text(method)}\n```\n\n"
          body = comment_markdown(method)
          out << body << "\n\n" unless body.empty?
        end
      end
      out
    end

    def superclass_name(klass)
      return nil unless klass.type == "class"

      superclass = klass.superclass
      name = superclass.respond_to?(:full_name) ? superclass.full_name : superclass
      name && name != "Object" ? name : nil
    end

    def superclass_link(klass)
      return nil unless klass.type == "class"

      superclass = klass.superclass
      return nil unless superclass
      return nil if superclass.respond_to?(:full_name) ? superclass.full_name == "Object" : superclass == "Object"
      return h(superclass) if superclass.is_a?(String)

      code_link(superclass)
    end

    def code_link(mod)
      if mod.respond_to?(:display?) && mod.display? && mod.respond_to?(:path)
        %(<a href="#{h(url(mod.path))}"><code>#{h(mod.full_name)}</code></a>)
      else
        name = mod.respond_to?(:full_name) ? mod.full_name : mod.to_s
        "<code>#{h(name)}</code>"
      end
    end

    def mixins(klass, kind)
      klass.public_send(kind).map { |mixin| code_link(mixin.module) }
    end

    # [heading, id, methods] for each group of methods on a class page.
    def method_groups(klass)
      groups = []
      klass.methods_by_type.each do |type, visibilities|
        visibilities.each do |visibility, methods|
          methods = methods.select(&:display?)
          next if methods.empty?

          kind = type == "class" ? (klass.type == "module" ? "Module methods" : "Class methods") : "Instance methods"
          heading = visibility == :public ? kind : "#{visibility.to_s.capitalize} #{kind.downcase}"
          groups << [heading, "#{visibility}-#{type}-methods", methods]
        end
      end
      groups
    end

    def method_label(method)
      "#{method.singleton ? '.' : '#'}#{method.name}"
    end

    def signature_text(method)
      if method.call_seq
        method.call_seq.strip.lines.map(&:strip).reject(&:empty?).join("\n")
      else
        "#{method.name}#{method.param_seq}"
      end
    end

    def signature_html(method)
      text = signature_text(method).gsub(/\s*(->|→)\s*/, " → ")
      language = method.call_seq ? "plaintext" : "ruby"
      Highlighter.highlight(text, language)
    end

    def type_signature_html(method)
      lines = method.respond_to?(:type_signature_lines) && method.type_signature_lines
      lines ||= @store.rbs_signature_for(method) if @store.respond_to?(:rbs_signature_for)
      return nil unless lines && defined?(RDoc::RbsHelper)

      RDoc::RbsHelper.signature_to_html(Array(lines), lookup: @store.type_name_lookup, from_path: page.path)
    rescue StandardError
      nil
    end

    def method_source_html(method)
      return nil unless method.token_stream

      source = dedent(method.tokens_to_s)
      return nil if source.strip.empty?

      HtmlFilter.new(store: @store, context: method.parent, from_path: page.path)
                .source(source, self_type: CodeLinker::Type.new(method.parent, method.singleton),
                                language: method.source_language)
    end

    def dedent(text)
      lines = text.lines
      indent = lines.reject { |line| line.strip.empty? }.map { |line| line[/\A */].length }.min || 0
      lines.map { |line| line.sub(/\A {0,#{indent}}/, "") }.join
    end

    def description_html(code_object, context)
      return nil if code_object.comment.nil? || code_object.comment.to_s.strip.empty?

      filtered(code_object.description, context: context)
    end

    def sidebar_node(node, level)
      render("sidebar_item", node: node, level: level)
    end

    def label(key, fallback)
      @config.label(key, fallback)
    end

    def logo
      @config.logo
    end

    def site_title
      @config["site_title"] == false ? nil : (@config["site_title"] || generator.title)
    end

    # The head setting's HTML, its relative URLs written from the site root.
    def head_html
      @config.head_html.gsub(/\b(href|src)="(?![a-z][a-z0-9+.-]*:|\/|#)/i) { "#{Regexp.last_match(1)}=\"#{rel_prefix}" }
    end

    # Fonts and colors from the typography and tokens settings, as CSS
    # variables.
    def theme_vars_css
      root = []
      typography = @config["typography"].is_a?(Hash) ? @config["typography"] : {}
      root << "--vp-font-family-base: #{typography['body_font_family']};" if typography["body_font_family"]
      root << "--vp-font-family-mono: #{typography['code_font_family']};" if typography["code_font_family"]
      tokens = @config["tokens"].is_a?(Hash) ? @config["tokens"] : {}
      root.concat(css_vars(tokens["light"]))
      dark = css_vars(tokens["dark"])
      css = +""
      # Doubled selectors: Turbo appends the stylesheets of a page at another
      # depth after this block (their relative links differ), and the theme's
      # own :root and .dark colours must not win then.
      css << "    :root:root { #{root.join(' ')} }\n" unless root.empty?
      css << "    :root.dark { #{dark.join(' ')} }\n" unless dark.empty?
      css
    end

    def css_vars(values)
      return [] unless values.is_a?(Hash)

      values.map do |name, value|
        name = name.to_s.strip
        "#{name.start_with?('--') ? name : "--#{name}"}: #{value};"
      end
    end

    def version
      @config["version"]
    end

    # The GitHub Sponsors link: { url:, text:, label: }, or nil.
    def sponsor_settings
      sponsor = @config["github_sponsor"]
      return nil unless sponsor.is_a?(Hash) && sponsor["enabled"] != false

      user = sponsor["user"] || sponsor["username"] || sponsor["account"]
      url = sponsor["url"] || (user && "https://github.com/sponsors/#{user}")
      return nil unless url

      { url: url, text: sponsor["text"] || "Sponsor", label: sponsor["label"] || "Sponsor on GitHub" }
    end

    def star_repository
      @config.github_star? ? @config.github_repository : nil
    end

    # The theme's metric buttons, for the hero.
    def star_button(variant: nil)
      repo = star_repository
      return "" unless repo

      klass = variant == "hero" ? "VPButton medium alt VPMetricButton VPMetricButtonGithub VPHeroStar" : "VPMetricButton VPMetricButtonGithub no-icon"
      show_count = @config.dig("github_star", "show_count") != false
      <<~HTML
        <a class="#{klass}" href="https://github.com/#{h(repo)}" aria-label="Star #{h(repo)} on GitHub" target="_blank" rel="noreferrer noopener" data-github-star-repo="#{h(repo)}" data-github-star-show-count="#{show_count}">
          <span class="VPMetricButtonIcon vpi-social-github" aria-hidden="true"></span>
          <span class="VPMetricButtonText">#{h(@config.dig('github_star', 'text') || 'Star')}</span>
          <span class="VPMetricButtonCount" data-vp-github-star-count aria-hidden="true" hidden></span>
        </a>
      HTML
    end

    def sponsor_button(variant: nil, text: nil)
      sponsor = sponsor_settings
      return "" unless sponsor

      klass = variant == "hero" ? "VPButton medium alt VPMetricButton VPMetricButtonSponsor VPHeroSponsor" : "VPMetricButton VPMetricButtonSponsor no-icon"
      <<~HTML
        <a class="#{klass}" href="#{h(sponsor[:url])}" aria-label="#{h(sponsor[:label])}" target="_blank" rel="noreferrer noopener">
          <span class="VPMetricButtonIcon VPMetricButtonSponsorIcon" aria-hidden="true">
        #{render('sponsor_heart')}
          </span>
          <span class="VPMetricButtonText">#{h(text || sponsor[:text])}</span>
        </a>
      HTML
    end

    DOWNLOADS_ICON = '<svg viewBox="0 0 16 16" focusable="false"><path d="M8 1.75a.75.75 0 0 1 .75.75v5.19l1.72-1.72a.75.75 0 1 1 1.06 1.06l-3 3a.75.75 0 0 1-1.06 0l-3-3a.75.75 0 0 1 1.06-1.06l1.72 1.72V2.5A.75.75 0 0 1 8 1.75ZM3.75 11a.75.75 0 0 1 .75.75v1h7v-1a.75.75 0 0 1 1.5 0v1.5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-1.5a.75.75 0 0 1 .75-.75Z"></path></svg>'

    def downloads_button
      settings = @config["gem_downloads"]
      return "" unless settings.is_a?(Hash) && settings["enabled"] != false

      gem = settings["gem"] || settings["name"]
      return "" unless gem

      url = settings["url"] || "https://rubygems.org/gems/#{gem}"
      label = settings["label"] || "View gem downloads"
      show_count = settings["show_count"] != false
      <<~HTML
        <a class="VPMetricButton VPMetricButtonDownloads no-icon" href="#{h(url)}" aria-label="#{h(label)}" target="_blank" rel="noreferrer noopener" data-rubygems-downloads-gem="#{h(gem)}" data-rubygems-downloads-show-count="#{show_count}" data-rubygems-downloads-label="#{h(label)}">
          <span class="VPMetricButtonIcon VPMetricButtonDownloadsIcon" aria-hidden="true">#{DOWNLOADS_ICON}</span>
          <span class="VPMetricButtonText"#{' hidden' if show_count}>#{h(settings['text'] || 'Downloads')}</span>
          <strong class="VPMetricButtonCount" data-vp-rubygems-downloads-count#{' hidden' unless show_count}>#{'... downloads' if show_count}</strong>
        </a>
      HTML
    end

    # Hero text: each ==part== is highlighted. The text is HTML.
    def hero_highlight(text)
      text = text.to_s
      return text unless text.scan("==").length.positive? && text.scan("==").length.even?

      text.split("==", -1).each_with_index.map { |part, index| index.odd? ? %(<mark class="VPHeroHighlight">#{part}</mark>) : part }.join
    end

    # An install command whose words wrap only at spaces, or after a "/".
    def install_command_html(command)
      words = command.to_s.strip.split(" ").map do |word|
        segments =
          if word.include?("/")
            parts = word.split("/", -1)
            parts.each_with_index.filter_map do |part, index|
              last = index == parts.length - 1
              next if last && part.empty?

              %(<span class="VPHeroInstallSegment">#{h(part)}#{'/' unless last}</span>#{'<wbr>' unless last || (index == parts.length - 2 && parts.last.empty?)})
            end.join
          else
            %(<span class="VPHeroInstallSegment">#{h(word)}</span>)
          end
        %(<span class="VPHeroInstallWord">#{segments}</span>)
      end
      %(<span data-vp-hero-copy-text>#{words.join('&#32;')}</span>)
    end

    def hero_badges_html(badges)
      items = Array(badges).map do |badge|
        if badge == "gem_downloads"
          downloads_button
        else
          link = badge["link"] || badge["url"]
          external = link.to_s.include?("://")
          attrs = link ? %( href="#{h(external ? link : url(link))}"#{' target="_blank" rel="noreferrer noopener"' if external}) : ""
          tag = link ? "a" : "span"
          if badge["image"]
            %(<#{tag} class="VPHeroBadge VPHeroBadgeImage"#{attrs}><img src="#{h(badge['image'])}" alt="#{h(badge['alt'])}" height="#{badge['height'] || 20}"></#{tag}>)
          else
            aria = badge["label"] ? %( aria-label="#{h(badge['label'])}#{": #{h(badge['value'])}" if badge['value']}") : ""
            value = badge["value"] ? %( <strong class="VPHeroBadgeValue">#{badge['value']}</strong>) : ""
            %(<#{tag} class="VPHeroBadge"#{attrs}#{aria}>#{badge['text']}#{value}</#{tag}>)
          end
        end
      end
      return "" if items.empty?

      %(<div class="VPHeroBadges" aria-label="Project badges">#{items.join('<span class="VPHeroBadgesDot" aria-hidden="true">&middot;</span>')}</div>)
    end
  end
end
