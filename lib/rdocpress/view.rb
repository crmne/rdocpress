# frozen_string_literal: true

require "erb"
require "cgi/escape"
require "time"
require "nokogiri"
require "pathname"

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
      file = template_file(name)
      template = (self.class.templates[file] ||= ERB.new(File.read(file), trim_mode: "-"))
      template.filename = file
      bind = binding
      locals.each { |key, value| bind.local_variable_set(key, value) }
      template.result(bind)
    end

    def self.templates
      @templates ||= {}
    end

    # A site's own template of the same name, in .rdocpress/templates/,
    # replaces the theme's: Jekyll VitePress's include overrides.
    def template_file(name)
      own = File.join(generator.site_dir, "templates", "#{name}.erb")
      File.file?(own) ? own : File.join(TEMPLATES, "#{name}.erb")
    end

    # A hook file from .rdocpress/ (head_end.html, doc_footer_end.html,
    # layout_end.html), as Jekyll VitePress's _includes/jekyll_vitepress/
    # hooks; its relative URLs are from the site root. "" when there is none.
    def hook(name)
      file = File.join(generator.site_dir, "#{name}.html")
      return "" unless File.file?(file)

      with_root_urls(File.read(file))
    end

    # +html+ with its relative href and src written from the site root.
    def with_root_urls(html)
      html.gsub(/\b(href|src)="(?![a-z][a-z0-9+.-]*:|\/|#)/i) { "#{Regexp.last_match(1)}=\"#{rel_prefix}" }
    end

    # This page's settings from pages:.
    def settings
      @settings ||= generator.page_settings(page)
    end

    # A per-page switch, as Jekyll VitePress reads it from front matter
    # (copy_page, prev, footer, ...): nil when the page doesn't set it.
    def page_option(key)
      return nil unless page.object.is_a?(RDoc::TopLevel)

      @config.page_option(page.object.full_name, key)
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
      "#{rel_prefix}#{generator.source_path(target) || target}"
    end

    def home?
      page.kind == :home
    end

    def sidebar?
      !home? && !full_width?
    end

    # The home page's settings: layout, hero, features.
    def home_settings
      generator.home || {}
    end

    def footer?
      footer = @config.footer
      return false unless footer && page_option("footer") != false

      home? || footer["show_on_docs"] == true
    end

    def doc_footer?
      @config.enabled?("doc_footer") && page_option("doc_footer") != false
    end

    def copy_page?
      @config.enabled?("copy_page") && page_option("copy_page") != false
    end

    # markdown_styles: false renders the page without .vp-doc's styles.
    def markdown_styles?
      settings["markdown_styles"] != false
    end

    # A page shown on its own, without sidebar or outline.
    def full_width?
      page.full_width == true
    end

    # The page's SEO metadata (see SEO#metadata_for), nil with SEO off.
    def seo
      return @seo if defined?(@seo)

      @seo = generator.seo_metadata(page)
    end

    def seo_head
      generator.seo.head_html(seo)
    end

    def title
      return seo["title"] if seo

      page.kind == :home || page.title == generator.title ? generator.title : "#{page.title} | #{generator.title}"
    end

    # The page's description: its description setting, else its first
    # paragraph, else the site's.
    def description
      @description ||= generator.page_description(page) || @config["description"]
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
      when :text then page_buttons(filtered(text_body))
      when :class then render("class", klass: page.object)
      when :home then page.object ? page_buttons(filtered(text_body)) : ""
      end
    end

    # A guide's HTML from RDoc. RDoc writes the main page to index.html but
    # its Markdown links relative to its source (docs/index.md links guide.md
    # as guide_md.html), while its cross-references start from index.html.
    # Links that name a page from the source's folder are made to start from
    # the page's own.
    def text_body
      html = page.object.description
      source_dir = File.dirname(page.object.http_url)
      return html if source_dir == File.dirname(page.path)

      fragment = Nokogiri::HTML5.fragment(html)
      fragment.css("a[href]").each do |link|
        target, anchor = link["href"].split("#", 2)
        next if target.empty? || target.start_with?("/") || target.match?(/\A[a-z][a-z0-9+.-]*:/i)

        rebased = Pathname.new(File.join(source_dir, target)).cleanpath.to_s
        next unless generator.page_path?(rebased)

        link["href"] = Paths.relative(page.path, anchor ? "#{rebased}##{anchor}" : rebased, folders: false)
      end
      fragment.to_html
    end

    # The title to show above a page given one in its settings whose content
    # has no <h1>, unless its auto_title is false.
    def auto_title(body)
      title = settings["title"]
      return nil if title.to_s.empty? || page_option("auto_title") == false || body.to_s.include?("<h1")

      title
    end

    def edit_link
      pattern = @config.edit_link_pattern
      return nil unless pattern && page.edit_path && page_option("edit_link") != false

      pattern.gsub(":path", page.edit_path)
    end

    def source_link(code_object)
      pattern = @config.source_link_pattern
      file = code_object.respond_to?(:file) ? code_object.file : nil
      return nil unless pattern && file && code_object.line

      pattern.gsub(":path", file.relative_name).gsub(":line", code_object.line.to_s)
    end

    # The time the page last changed: its last_updated_at setting, else
    # its source's last commit. nil when last_updated is off.
    def last_updated
      return nil unless @config.enabled?("last_updated") && page_option("last_updated") != false

      pinned = page_option("last_updated_at")
      return Time.parse(pinned.to_s).iso8601 if pinned

      generator.last_updated(page.edit_path)
    rescue ArgumentError
      generator.last_updated(page.edit_path)
    end

    # last_updated.format: "vitepress" (the default) formats the date in the
    # reader's browser; a strftime string formats it here.
    def last_updated_format
      @config.dig("last_updated", "format") || "vitepress"
    end

    def last_updated_text(iso)
      format = last_updated_format
      return iso if format == "vitepress"

      Time.parse(iso).strftime(format)
    rescue ArgumentError
      iso
    end

    # [[href, title], [href, title]] for the pager, from the sidebar's order;
    # prev and next settings change or remove either side.
    def pager
      order = generator.pages_in_order
      current = order.index(page.path)
      sides =
        if current
          previous_path = current.positive? ? order[current - 1] : nil
          next_path = order[current + 1]
          [previous_path, next_path].map { |path| path && [url(path), page_label(path)] }
        else
          [nil, nil]
        end
      %w[prev next].each_with_index.map do |key, index|
        option = page_option(key)
        if option == false
          nil
        elsif option.is_a?(Hash) && (option["link"] || option["url"])
          [url(option["link"] || option["url"]), option["text"] || option["title"] || sides[index]&.last]
        else
          sides[index]
        end
      end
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

      link = item["url"] || item["link"]
      link && link.delete_prefix("/") == page.path
    end

    # The version selector: { current:, items: [{ title:, url:, external:,
    # active: }] }, or nil. rdocpress build fills it in for versioned docs;
    # otherwise the versions setting's items drive it, with current: auto
    # standing for the version setting.
    def versions_menu
      built = generator.version
      data = built["items"] ? { "current" => built["id"], "items" => built["items"] } : @config.section("versions")
      items = Array(data["items"]).select { |item| item.is_a?(Hash) && item["url"] }
      return nil if items.empty?

      current = data["current"] == "auto" ? generator.site_version : data["current"]
      items = items.map do |item|
        external = item["external"] == true || item["url"].to_s.include?("://")
        key = item["id"] || item["title"]
        { title: item["title"], url: external ? item["url"] : url(item["url"]), external: external,
          active: [key, item["title"]].include?(current) }
      end
      label = items.find { |item| item[:active] }&.dig(:title) || current || "Version"
      { label: label, items: items }
    end

    # The banner on unreleased and older versions: its HTML, or nil.
    def version_banner
      version = generator.version
      return nil unless version["kind"] && !%w[stable current].include?(version["kind"])

      site = @config["title"] || @config.dig("branding", "site_title") || generator.title
      text =
        if version["kind"] == "next"
          label(:version_banner_next, "You're reading the docs for unreleased :site from :branch.")
        else
          label(:version_banner_older, "You're reading the docs for :site :version.")
        end
      stable_title = version.dig("stable", "title").to_s.sub(" (stable)", "")
      link = label(:version_banner_link, "Read the :stable docs").gsub(":stable", stable_title)
      text = h(text).gsub(":site", h(site)).gsub(":version", h(version["title"]))
                    .gsub(":branch", "<code>#{h(version['branch'])}</code>")
      %(<div class="VPVersionBanner" id="vp-version-banner" role="note">\n  <p>\n    #{text}\n    <a href="#{h(url(version.dig('stable', 'url')))}">#{h(link)}</a>\n  </p>\n</div>)
    end

    # The header call to action, nav_cta: { text:, url:, style: }, or nil.
    def nav_cta
      cta = @config["nav_cta"]
      return nil unless cta.is_a?(Hash) && cta["enabled"] != false

      text = cta["text"] || cta["label"]
      link = cta["url"] || cta["link"]
      return nil unless text && link

      style = [("--vp-nav-cta-bg: #{cta['color']};" if cta["color"]),
               ("--vp-nav-cta-text: #{cta['text_color']};" if cta["text_color"])].compact.join(" ")
      { text: text, url: url(link), style: style, external: link.to_s.match?(%r{\A[a-z]+://}i),
        target: cta["target"], rel: cta["rel"] }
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
      # An erb: true page's Markdown is what its ERB rendered.
      return file.comment.text if config.page(file.full_name)["erb"] == true && file.comment.respond_to?(:text)

      # RDoc writes from the output folder, so a relative source path is
      # read from the folder rdoc ran in.
      path = file.absolute_name && File.expand_path(file.absolute_name, generator.base_dir.to_s)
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

    # The tab icons, as attributes of <link> elements: branding.favicon's
    # set when the site gives one, else the logo, else the theme's.
    def icon_links
      favicon = @config.dig("branding", "favicon")
      unless favicon.is_a?(Hash)
        icon = logo && (logo["favicon"] || logo["default"] || logo["light"])
        return [{ "rel" => "icon", "href" => icon ? url(icon) : asset("images/theme/vitepress-logo-mini.svg") }]
      end

      links = []
      png = favicon["png"]
      if png
        path = png.is_a?(Hash) ? png["path"] : png
        links << { "rel" => "icon", "type" => "image/png", "href" => url(path),
                   "sizes" => (png["sizes"] if png.is_a?(Hash)) }.compact
      end
      links << { "rel" => "icon", "type" => "image/svg+xml", "href" => url(favicon["svg"]) } if favicon["svg"]
      links << { "rel" => "shortcut icon", "href" => url(favicon["ico"]) } if favicon["ico"]
      if favicon["apple_touch_icon"]
        links << { "rel" => "apple-touch-icon", "sizes" => "180x180", "href" => url(favicon["apple_touch_icon"]) }
      end
      links << { "rel" => "manifest", "href" => url(favicon["manifest"]) } if favicon["manifest"]
      links
    end

    def site_title
      @config.site_title(generator.title)
    end

    # Fonts and colors from the typography and tokens settings, as CSS
    # variables.
    def theme_vars_css
      root = []
      typography = @config["typography"].is_a?(Hash) ? @config["typography"] : {}
      root << "--vp-font-family-base: #{typography['body_font_family']};" if typography["body_font_family"]
      root << "--vp-font-family-mono: #{typography['code_font_family']};" if typography["code_font_family"]
      root << "--vp-font-family-heading: #{typography['heading_font_family']};" if typography["heading_font_family"]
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

    # The GitHub Sponsors link: { url:, text:, label: }, or nil.
    # The navbar button needs github_sponsor set; a hero's sponsor: true
    # action (+hero+) also works from .github/FUNDING.yml alone.
    def sponsor_settings(hero: false)
      sponsor = @config["github_sponsor"]
      return nil if sponsor == false || (sponsor.is_a?(Hash) && sponsor["enabled"] == false)

      sponsor = {} unless sponsor.is_a?(Hash)
      return nil if @config["github_sponsor"].nil? && !hero

      user = sponsor["user"] || sponsor["username"] || sponsor["account"] || @config.funding_account
      url = sponsor["url"] || (user && "https://github.com/sponsors/#{user}")
      return nil unless url

      { url: url, text: sponsor["text"] || "Sponsor", label: sponsor["label"] || "Sponsor on GitHub" }
    end

    def star_repository
      @config.github_star? ? @config.github_repository : nil
    end

    PLACEHOLDER = %r{<(span|div)\s+data-rdocpress="([a-z-]+)"([^>]*)>\s*</\1>}

    # The theme's buttons inside a page, where Jekyll pages include them:
    # <div data-rdocpress="github-star"></div> in a paragraph of its own (RDoc
    # escapes inline HTML), with data-repository,
    # data-text, data-user or data-gem as the includes take them, and
    # github-sponsor, gem-downloads or download (hero.download's tabs).
    def page_buttons(html)
      html.gsub(PLACEHOLDER) do
        kind = Regexp.last_match(2)
        options = Regexp.last_match(3).scan(/data-([a-z-]+)="([^"]*)"/).to_h { |key, value| [key, CGI.unescapeHTML(value)] }
        case kind
        when "github-star" then star_button(repository: options["repository"], text: options["text"])
        when "github-sponsor" then sponsor_button(text: options["text"], user: options["user"])
        when "gem-downloads" then downloads_button(gem: options["gem"])
        when "download"
          download = settings["download"] || home_settings.dig("hero", "download")
          download.is_a?(Hash) ? render("hero_download", download: download, id: options["id"] || "vp-dl-page") : ""
        else Regexp.last_match(0)
        end.strip
      end
    end

    # The theme's metric buttons, for the hero and pages.
    def star_button(variant: nil, repository: nil, text: nil)
      repo = repository || star_repository
      return "" unless repo

      klass = variant == "hero" ? "VPButton medium alt VPMetricButton VPMetricButtonGithub VPHeroStar" : "VPMetricButton VPMetricButtonGithub no-icon"
      show_count = @config.dig("github_star", "show_count") != false
      stars = show_count && repo == @config.github_repository ? generator.star_count : nil
      count = stars && stars.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
      <<~HTML
        <a class="#{klass}" href="https://github.com/#{h(repo)}" aria-label="Star #{h(repo)} on GitHub" target="_blank" rel="noreferrer noopener" data-github-star-repo="#{h(repo)}" data-github-star-show-count="#{show_count}">
          <span class="VPMetricButtonIcon vpi-social-github" aria-hidden="true"></span>
          <span class="VPMetricButtonText">#{h(text || @config.dig('github_star', 'text') || 'Star')}</span>
          <span class="VPMetricButtonCount" data-vp-github-star-count aria-hidden="true"#{count ? "" : " hidden"}>#{count}</span>
        </a>
      HTML
    end

    def sponsor_button(variant: nil, text: nil, user: nil)
      sponsor = sponsor_settings(hero: variant == "hero")
      sponsor = { url: "https://github.com/sponsors/#{user}", text: "Sponsor", label: "Sponsor #{user} on GitHub" } if user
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

    def downloads_button(gem: nil)
      settings = @config["gem_downloads"]
      settings = {} if gem && !settings.is_a?(Hash)
      return "" unless settings.is_a?(Hash) && settings["enabled"] != false

      url = gem && gem != (settings["gem"] || settings["name"]) ? "https://rubygems.org/gems/#{gem}" : settings["url"]
      gem ||= settings["gem"] || settings["name"]
      return "" unless gem

      url ||= "https://rubygems.org/gems/#{gem}"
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

    # Jekyll VitePress's vp_image: a path, or { src:, light:, dark:, alt:,
    # width:, height: }, as one image or a light and a dark one.
    def vp_image(image, css_class: nil, alt: nil, width: nil, height: nil)
      image = { "src" => image } unless image.is_a?(Hash)
      classes = ["VPImage", css_class].compact.join(" ")
      size = { alt: image["alt"] || alt, width: image["width"] || width, height: image["height"] || height }
      tag = lambda do |src, extra|
        address = src.to_s.match?(%r{://|\Adata:}) ? src : url(src)
        attributes = size.compact.map { |key, value| %( #{key}="#{h(value)}") }.join
        %(<img class="#{classes}#{extra}" src="#{h(address)}"#{attributes}>)
      end
      if image["light"] && image["dark"]
        "#{tag.call(image['light'], ' light')}\n#{tag.call(image['dark'], ' dark')}"
      elsif (single = image["light"] || image["dark"] || image["src"] || image["path"])
        tag.call(single, "")
      else
        ""
      end
    end

    # href, target and rel for a link, as the theme's link_attrs: external
    # links open in a new tab unless told otherwise.
    def link_attributes(href, target: nil, rel: nil)
      href = href.to_s.empty? ? "#" : href.to_s
      external = href.include?("://") || href.start_with?("mailto:", "tel:")
      target = "_blank" if external && target.to_s.empty?
      rel = "noreferrer" if external && rel.to_s.empty?
      attributes = %(href="#{h(external ? href : url(href))}")
      attributes += %( target="#{h(target)}") unless target.to_s.empty?
      attributes += %( rel="#{h(rel)}") unless rel.to_s.empty?
      attributes
    end

    # The version {version} stands for in hero.download: its own version, or
    # the site's, without a leading v.
    def download_version(download)
      (download["version"] || generator.site_version).to_s.sub(/\A[vV]/, "")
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
