# frozen_string_literal: true

require "erb"
require "fileutils"
require "json"
require "yaml"
require "pathname"
require "set"
require "open3"
require "cgi/escape"
require "rdoc/generator/markup"

module Rdocpress
  # Settings rdoc's command line adds for this generator.
  module OptionsExtension
    attr_accessor :rdocpress_config
  end
end

RDoc::Options.include(Rdocpress::OptionsExtension)

# RDoc, which rdocpress adds a generator to.
module RDoc
  # RDoc's output formats.
  module Generator
    # Writes VitePress-style documentation, chosen with <tt>rdoc -f rdocpress</tt>.
    class Rdocpress
      ::RDoc::RDoc.add_generator self

      DESCRIPTION = "VitePress-style HTML, with Turbo page changes and linked code"

      def self.setup_options(options)
        parser = options.option_parser
        parser.separator nil
        parser.separator "rdocpress generator options:"
        parser.separator nil
        parser.on("--rdocpress-config=FILE", String,
                  "Theme settings file. Defaults to .rdocpress.yml",
                  "in the current directory.") do |value|
          options.rdocpress_config = value
        end
      end

      attr_reader :store, :options, :config, :classes, :files, :base_dir, :outputdir

      def initialize(store, options)
        @store = store
        @options = options
        @base_dir = Pathname.pwd.expand_path
        @config = ::Rdocpress::Config.load(options.rdocpress_config, base_dir: @base_dir.to_s)
        @dry_run = options.dry_run
      end

      # RDoc asks generators where class and file pages go.
      def class_dir = nil
      def file_dir = nil

      def generate
        setup
        copy_assets
        @pages = build_pages
        @card_images = @dry_run ? {} : ::Rdocpress::SocialCards.write(self, @pages)
        @pages.each { |page| write_page(page) }
        write_redirects
        write_discovery_files
        write_search_index
        write_llms_txt
        copy_static
      end

      def title
        @config.title(@options.title || "Documentation")
      end

      # The version being built, from rdocpress build: { "id", "kind"
      # (stable, next, older), "path", "label", "title", ... }. {} for a site
      # built on its own.
      def version
        @version ||= begin
          value = ENV["RDOCPRESS_VERSION"].to_s
          value.empty? ? {} : JSON.parse(value)
        rescue JSON::ParserError
          {}
        end
      end

      # The project's version, from the version setting ({ value: "1.2.3" } or
      # { file: lib/x/version.rb } holding VERSION = "..."), or the release
      # rdocpress build is documenting.
      def site_version
        return @site_version if defined?(@site_version)

        setting = @config["version"]
        @site_version =
          if setting.is_a?(Hash) && setting["value"]
            setting["value"].to_s
          elsif setting.is_a?(Hash) && setting["file"]
            path = File.expand_path(setting["file"], @base_dir.to_s)
            File.file?(path) ? File.read(path)[/VERSION\s*=\s*["']([^"']+)["']/, 1] : nil
          elsif setting.is_a?(String)
            setting
          else
            version["release"]
          end
      end

      def stable?
        %w[stable current].include?(version.fetch("kind", "current"))
      end

      # The label page titles carry outside the stable docs, such as Next.
      def version_label
        stable? ? nil : version["label"]
      end

      # The absolute URL of this build's root: url, baseurl and the version's
      # path, with a trailing slash. nil without a url.
      def root_url
        base = @config["url"].to_s.strip.sub(%r{/+\z}, "")
        return nil if base.empty?

        path = [@config["baseurl"], version["path"]].map { |part| part.to_s.strip.delete_prefix("/").delete_suffix("/") }
                                                    .reject(&:empty?).join("/")
        path.empty? ? "#{base}/" : "#{base}/#{path}/"
      end

      # The star count for the github_star repository, read once per build:
      # github_star.count, or GitHub's API unless fetch_count is false or the
      # build is offline (RDOCPRESS_OFFLINE or JEKYLL_VITEPRESS_OFFLINE). nil
      # leaves it to the browser.
      def star_count
        return @star_count if defined?(@star_count)

        settings = @config.section("github_star")
        @star_count =
          if !@config.github_star? || settings["show_count"] == false
            nil
          elsif settings["count"].to_s.match?(/\A\d+\z/)
            settings["count"].to_i
          elsif settings["fetch_count"] != false && !offline?
            fetch_star_count(@config.github_repository)
          end
      end

      def offline?
        %w[RDOCPRESS_OFFLINE JEKYLL_VITEPRESS_OFFLINE].any? do |name|
          value = ENV.fetch(name, "").strip.downcase
          !value.empty? && !%w[0 false no].include?(value)
        end
      end

      def fetch_star_count(repository)
        require "net/http"
        uri = URI("https://api.github.com/repos/#{repository}")
        request = Net::HTTP::Get.new(uri)
        request["Accept"] = "application/vnd.github+json"
        request["User-Agent"] = "rdocpress"
        token = ENV["GITHUB_TOKEN"].to_s.strip
        request["Authorization"] = "Bearer #{token}" unless token.empty?
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 3) { |http| http.request(request) }
        raise "GitHub answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        Integer(JSON.parse(response.body)["stargazers_count"])
      rescue StandardError => e
        warn "rdocpress: Couldn't read #{repository}'s star count (#{e.message}); the button shows it once the " \
             "browser can. Set GITHUB_TOKEN when building, or github_star.count."
        nil
      end

      # The docs root as a path on the host, such as /repo/next/.
      def root_path
        path = [@config["baseurl"], version["path"]].map { |part| part.to_s.strip.delete_prefix("/").delete_suffix("/") }
                                                    .reject(&:empty?).join("/")
        path.empty? ? "/" : "/#{path}/"
      end

      def seo
        @seo ||= ::Rdocpress::SEO.new(self)
      end

      # The page's SEO metadata, or nil when SEO is off for it.
      def seo_metadata(page)
        (@seo_metadata ||= {}).fetch(page.path) { @seo_metadata[page.path] = seo.metadata_for(seo_item(page)) }
      end

      def seo_item(page)
        ::Rdocpress::SEO::Item.new(
          url: page.kind == :home ? "" : paths.url(page.path), title: page.kind == :home ? title : page.title,
          description: page_description(page), data: seo_data(page), home: page.path == "index.html",
          ancestors: (sidebar_ancestors[page.path] || []).map { |node| [node[:title], paths.url(node[:path])] },
          modified: last_updated(page.edit_path), source: page.edit_path
        )
      end

      # A page's settings for SEO, with its generated social card as its
      # image when it has no image of its own.
      def seo_data(page)
        card = (@card_images || {})[page.path]
        card ? page_settings(page).merge("image" => card) : page_settings(page)
      end

      # A page's description: its description setting, else its first
      # paragraph, else (on the home page) the site's.
      def page_description(page)
        settings = page_settings(page)
        return settings["description"] if settings["description"]

        case page.kind
        when :text then lead_paragraph(page.object)
        when :class
          text = lead_paragraph(page.object) || plain_text(page.object.description)
          text[/\A.*?[.!?](?=\s|\z)/m] || text[0, 200]
        end
      end

      # The sidebar entries above each page, by RDoc's path: { path => [node] }.
      def sidebar_ancestors
        @sidebar_ancestors ||= begin
          ancestors = {}
          walk = lambda do |nodes, above|
            nodes.each do |node|
              ancestors[node[:path]] ||= above if node[:path]
              walk.call(node[:children], node[:path] ? above + [node] : above) if node[:children]
            end
          end
          sidebar_groups.each { |group| walk.call(group[:items], []) }
          ancestors
        end
      end

      # The folder of the site's own files next to .rdocpress.yml: hooks
      # (head_end.html, ...) and templates/ that replace the theme's.
      def site_dir
        @site_dir ||= File.join(@base_dir.to_s, ".rdocpress")
      end

      # A text page's first paragraph as plain text, for its description.
      # The first paragraph of a page's or class's comment, as text. A class
      # documented in several files has a document per file.
      def lead_paragraph(object)
        comment = object.comment
        comment = comment.parse if comment.respond_to?(:parse)
        return nil unless comment.is_a?(::RDoc::Markup::Document)

        paragraph = first_paragraph(comment)
        return nil unless paragraph

        text = plain_text(::RDoc::Markup::Document.new(paragraph).accept(::RDoc::Markup::ToHtml.new))
        text.empty? ? nil : text
      rescue StandardError
        nil
      end

      def first_paragraph(document)
        document.parts.each do |part|
          return part if part.is_a?(::RDoc::Markup::Paragraph)

          found = part.is_a?(::RDoc::Markup::Document) && first_paragraph(part)
          return found if found
        end
        nil
      end

      def main_page
        @main_page ||= @files.find { |file| file.full_name == @options.main_page }
      end

      # Whether RDoc writes a guide or class page at +path+, a path from the
      # site root under RDoc's names.
      def page_path?(path)
        @page_paths ||= (text_pages.flat_map { |file| [file.path, file.http_url] } + api_classes.map(&:path)).to_set
        @page_paths.include?(path)
      end

      def text_pages
        @text_pages ||= @files.select { |file| file.text? && file.display? }
      end

      def api_classes
        @api_classes ||= @classes.select { |klass| klass.display? && !klass.is_alias_for }
      end

      # Sidebar groups: [{ title:, items: [node] }], node = { title:, path:, children: }
      def sidebar_groups
        @sidebar_groups ||= begin
          groups = @config["sidebar"].is_a?(Array) ? @config["sidebar"] : default_sidebar
          groups.filter_map { |group| sidebar_group(group) }
        end
      end

      def pages_in_order
        @pages_in_order ||= begin
          paths = []
          walk = lambda do |nodes|
            nodes.each do |node|
              paths << node[:path] if node[:path]
              walk.call(node[:children]) if node[:children]
            end
          end
          sidebar_groups.each { |group| walk.call(group[:items]) }
          paths.uniq
        end
      end

      def last_updated(path)
        return nil unless path && git?

        @last_updated ||= {}
        @last_updated.fetch(path) do
          out, status = Open3.capture2("git", "log", "-1", "--format=%cI", "--", path, chdir: @base_dir.to_s)
          @last_updated[path] = status.success? && !out.strip.empty? ? out.strip : nil
        end
      end

      # Where each page is written, from the urls setting.
      def paths
        @paths ||= ::Rdocpress::Paths.new(page_outputs, folders: folders?)
      end

      def rouge_css
        # Rouge themes of the project's own, from the syntax file setting.
        if (file = @config.dig("syntax", "file")) && !@rouge_themes_loaded
          load File.expand_path(file, @base_dir.to_s)
          @rouge_themes_loaded = true
        end
        @rouge_css ||= ::Rdocpress::Highlighter.css(@config.light_syntax_theme, @config.dark_syntax_theme)
      end

      private

      # path is RDoc's name for the page, which its links use; output is the
      # file it is written to, which differs with the urls setting.
      Page = Struct.new(:path, :output, :title, :kind, :object, :markdown, :edit_path, :collection, :full_width,
                        keyword_init: true) do
        # The page's address from the docs root, as links show it: chat/.
        def url(folders: true)
          folders ? ::Rdocpress::Paths.pretty(output || path) : (output || path)
        end
      end

      def setup
        @outputdir = Pathname.new(@options.op_dir).expand_path(@base_dir)
        @classes = @store.all_classes_and_modules.sort
        @files = @store.all_files.sort
      end

      def git?
        return @git if defined?(@git)

        _, status = Open3.capture2e("git", "rev-parse", "--is-inside-work-tree", chdir: @base_dir.to_s)
        @git = status.success?
      rescue StandardError
        @git = false
      end

      def default_sidebar
        groups = []
        # The 404 page stands outside the docs, as in Jekyll.
        guides = text_pages.map(&:full_name).reject { |name| seo.not_found?(@config.page(name)["permalink"]) }
        groups << { "title" => @config.label(:guide, "Guide"), "pages" => guides } unless guides.empty?
        groups << { "title" => @config.label(:api, "API Reference"), "api" => true } unless api_classes.empty?
        groups
      end

      def sidebar_group(group)
        title = group["title"] || "Pages"
        collection = group["collection"] || (group["api"] ? "api" : "guide")
        items =
          if group["api"]
            api_tree(group["api"])
          else
            Array(group["pages"]).filter_map { |entry| page_node(entry, collection) }
          end
        return nil if items.empty?

        { title: title, items: items, collapsed: group["collapsed"] == true, collection: collection }
      end

      def page_node(entry, collection)
        if entry.is_a?(Hash)
          return { title: entry["title"], path: nil, url: entry["link"] || entry["url"] } if entry["link"] || entry["url"]

          children = Array(entry["children"]).filter_map { |child| page_node(child, collection) }
          title = entry["title"]
          entry = entry["page"]
        end
        file = find_text_page(entry)
        unless file
          warn "rdocpress: no page #{entry} in the sidebar settings"
          return nil
        end
        page_collections[file.path] ||= collection
        (@page_titles ||= {})[file.full_name] ||= title if title
        node = { title: title || page_title(file), path: file.path }
        node[:children] = children if children && !children.empty?
        node
      end

      def find_text_page(name)
        text_pages.find { |page| page.full_name == name || page.full_name.sub(/\.\w+\z/, "") == name }
      end

      # The sidebar group, and so the nav section, each page belongs to.
      def page_collections
        @page_collections ||= {}
      end

      def api_tree(selection)
        roots =
          if selection.is_a?(Array)
            selection.filter_map { |name| @store.find_class_or_module(name) }
          else
            api_classes.select { |klass| !klass.parent.is_a?(::RDoc::ClassModule) || !klass.parent.display? }
          end
        nest = roots.length > 1
        roots.sort_by(&:full_name).map { |klass| class_node(klass, nest ? 1 : 0, selection.is_a?(Array)) }
      end

      def class_node(klass, depth, full_name)
        children = (klass.classes_and_modules.select { |child| child.display? && !child.is_alias_for })
                   .sort_by(&:name)
                   .map { |child| class_node(child, depth + 1, false) }
        node = { title: full_name ? klass.full_name : klass.name, path: klass.path, kind: klass.type }
        unless children.empty?
          node[:children] = children
          node[:collapsed] = depth.positive?
        end
        node
      end

      # The home page's settings (layout: home, hero, features), or nil when
      # the main page is an ordinary page.
      def home
        settings = @config.page(main_page&.full_name)
        settings["layout"] == "home" ? settings : nil
      end

      def home?
        !home.nil?
      end

      # A page's own settings from pages:, by its file.
      def page_settings(page)
        page.object.is_a?(::RDoc::TopLevel) ? @config.page(page.object.full_name) : {}
      end
      public :home, :home?, :page_settings

      def page_title(file)
        @page_titles ||= {}
        @page_titles[file.full_name] ||=
          if (title = @config.page(file.full_name)["title"])
            title
          elsif file == main_page
            @config.label(:introduction, "Introduction")
          else
            (file.comment.respond_to?(:parse) ? first_heading(file) : nil) || file.page_name
          end
      end

      def first_heading(file)
        document = file.comment.parse
        heading = document.parts.find { |part| part.is_a?(::RDoc::Markup::Heading) }
        heading&.plain_html&.then { |html| CGI.unescapeHTML(html.gsub(/<[^>]+>/, "")).strip }
      rescue StandardError
        nil
      end

      def build_pages
        pages = []
        # RDoc gives the main page the path index.html. With a home page
        # configured, the main page's text shows below its hero.
        pages << Page.new(path: "index.html", output: "index.html", title: title, kind: :home, object: main_page) if home?
        text_pages.each do |file|
          next if home? && file.path == "index.html"

          sidebar_groups
          pages << Page.new(path: file.path, output: paths.output(file.path), title: page_title(file), kind: :text, object: file,
                            edit_path: file.full_name, collection: page_collections[file.path] || "guide",
                            full_width: @config.page(file.full_name)["layout"] == "page")
        end
        api_classes.each do |klass|
          pages << Page.new(path: klass.path, output: paths.output(klass.path), title: klass.full_name, kind: :class, object: klass,
                            edit_path: klass.in_files.first&.full_name, collection: "api")
        end
        pages
      end

      def write_page(page)
        view = ::Rdocpress::View.new(self, page)
        html = paths.relink_html(view.render_page, from_source: page.path, from_output: page.output)
        markdown = view.markdown
        (@markdowns ||= {})[page.path] = markdown
        return if @dry_run

        out = @outputdir + page.output
        out.dirname.mkpath
        out.write(html)
        return unless markdown

        markdown_out = @outputdir + ::Rdocpress::Paths.markdown(page.output)
        markdown_out.dirname.mkpath
        markdown_out.write(markdown)
      end

      public

      # RDoc's name for a page's Markdown copy, which links in templates use;
      # the urls setting moves it with its page.
      def markdown_path(path)
        path.sub(/\.html\z/, ".md")
      end

      private

      # RDoc's path for each page that the urls setting or a page's permalink
      # moves, and the file it is written to instead:
      #
      #   urls:
      #     pages: ":name/"     # docs/getting-started/chat.md -> chat/
      #     api: "api/:path"    # RubyLLM::Chat -> api/RubyLLM/Chat.html
      #   pages:
      #     docs/compare/ai-sdk.md:
      #       permalink: /compare/ai-sdk/
      #
      # In a pattern, :path is the page's source file or class path without
      # its extension (docs/getting-started/chat, RubyLLM/Chat) and :name its
      # last part. A
      # pattern ending in / makes a folder with an index.html, shown as chat/.
      def page_outputs
        settings = @config.section("urls")
        outputs = {}
        taken = {}
        add = lambda do |source, pattern, full_name, name|
          next unless (pattern = @config.page(full_name)["permalink"] || pattern)

          output = expand_url(pattern, name)
          next if output == source

          if taken[output]
            warn "rdocpress: #{full_name} and #{taken[output]} would both be written to #{output}; " \
                 "#{full_name} keeps #{source}"
            next
          end
          taken[output] = full_name
          outputs[source] = output
          outputs[markdown_path(source)] = ::Rdocpress::Paths.markdown(output)
        end
        text_pages.each do |file|
          next if file == main_page || file.path == "index.html"

          add.call(file.path, settings["pages"], file.full_name, file.full_name.sub(/\.\w+\z/, ""))
        end
        api_classes.each { |klass| add.call(klass.path, settings["api"], klass.full_name, klass.path.sub(/\.html\z/, "")) }
        # RDoc writes the main page to index.html, but links written to its
        # file point at the name it would have had (README_md.html).
        if main_page && main_page.http_url != main_page.path
          outputs[main_page.http_url] = "index.html"
          outputs[markdown_path(main_page.http_url)] = "index.md"
        end
        outputs
      end

      def expand_url(pattern, path)
        url = pattern.to_s.delete_prefix("/").gsub(":path", path).gsub(":name", File.basename(path))
        return "#{url}index.html" if url.empty? || url.end_with?("/")

        File.extname(url).empty? ? "#{url}.html" : url
      end

      # Whether pages are linked as folders (chat/): with the urls setting or
      # any permalink.
      def folders?
        return @folders if defined?(@folders)

        @folders = @config["urls"].is_a?(Hash) ||
                   @config.section("pages").values.any? { |settings| settings.is_a?(Hash) && settings["permalink"] }
      end

      # Pages at old addresses that send readers on to the new ones: a page's
      # redirect_from, as jekyll-redirect-from reads it, and the redirects
      # setting, which can also point at a class or a URL:
      #
      #   pages:
      #     docs/getting-started/chat.md:
      #       redirect_from: [/guides/chat/]
      #   redirects:
      #     api/: RubyLLM
      def write_redirects
        redirects = @config.section("redirects").dup
        @config.section("pages").each do |name, settings|
          next unless settings.is_a?(Hash)

          Array(settings["redirect_from"]).each { |from| redirects[from.to_s] ||= name }
        end
        return if redirects.empty? || @dry_run

        written = @pages.map(&:output).to_set
        redirects.each do |from, to|
          from = from.to_s.delete_prefix("/")
          files = redirect_files(from)
          if files.any? { |file| written.include?(file) }
            warn "rdocpress: not redirecting #{from}, a page is written there"
            next
          end
          target = redirect_target(to.to_s)
          unless target
            warn "rdocpress: no page #{to} to redirect #{from} to"
            next
          end
          files.each do |file|
            href = target.match?(%r{\A[a-z][a-z0-9+.-]*:}i) ? target : ::Rdocpress::Paths.relative(file, target, folders: paths.folders?)
            out = @outputdir + file
            out.dirname.mkpath
            out.write(redirect_html(href, target))
          end
        end
      end

      # The files a redirect from +from+ is written to: a folder's index.html,
      # and for an address without a trailing slash or extension, such as
      # guides/chat, guides/chat.html too, where jekyll-redirect-from writes it.
      def redirect_files(from)
        return [from] unless from.empty? || from.end_with?("/") || File.extname(from).empty?

        folder = "#{from.chomp('/')}/index.html".delete_prefix("/")
        from.empty? || from.end_with?("/") ? [folder] : [folder, "#{from}.html"]
      end

      # RDoc's path for a link written as a page's source file, such as
      # docs/guide.md#install, so settings can name pages by file; nil for
      # anything else.
      def source_path(target)
        name, anchor = target.split("#", 2)
        return nil unless name.match?(/\.(md|rdoc|txt)\z/i)

        path = main_page && name == main_page.full_name ? "index.html" : find_text_page(name)&.path
        path && (anchor ? "#{path}##{anchor}" : path)
      end
      public :source_path

      def redirect_target(to)
        return to if to.match?(%r{\A[a-z][a-z0-9+.-]*:}i)

        name, anchor = to.split("#", 2)
        source = find_text_page(name)&.path || @store.find_class_or_module(name)&.path
        source = "index.html" if main_page && name == main_page.full_name
        return nil unless source

        output = paths.output(source)
        anchor ? "#{output}##{anchor}" : output
      end

      def redirect_html(href, target)
        canonical = @config["url"] && !target.match?(%r{\A[a-z][a-z0-9+.-]*:}i) ? @config["url"].to_s.sub(%r{/?\z}, "/") + ::Rdocpress::Paths.pretty(target) : href
        escaped = CGI.escapeHTML(href)
        <<~HTML
          <!DOCTYPE html>
          <html lang="#{CGI.escapeHTML(@config['lang'] || 'en')}">
          <head>
            <meta charset="utf-8">
            <title>Redirecting</title>
            <link rel="canonical" href="#{CGI.escapeHTML(canonical)}">
            <meta name="robots" content="noindex">
            <meta http-equiv="refresh" content="0; url=#{escaped}">
            <script>var to = #{JSON.generate(href)}; location.replace(location.hash && to.indexOf("#") < 0 ? to + location.hash : to);</script>
          </head>
          <body><p>This page has moved to <a href="#{escaped}">#{escaped}</a>.</p></body>
          </html>
        HTML
      end

      def copy_assets
        return if @dry_run

        source = Pathname.new(::Rdocpress::ROOT) + "assets"
        target = @outputdir + "assets"
        target.mkpath
        FileUtils.cp_r(source.children, target)
        (target + "css" + "rouge.css").write(rouge_css)
        (target + "css" + "fonts.css").write(fonts_css) if fonts_css?
      end

      # typography.fonts: the site's own fonts.
      def fonts
        Array(@config.dig("typography", "fonts")).select { |font| font.is_a?(Hash) && font["family"] && font["src"] }
      end

      def fonts_css?
        fonts.any?
      end

      # @font-face rules for typography.fonts, in assets/css/fonts.css, so
      # each font's address is the same from every page.
      def fonts_css
        fonts.map do |font|
          src = font["src"].to_s
          src = "../../#{src.delete_prefix('/')}" unless src.match?(%r{\A([a-z][a-z0-9+.-]*:|//)}i)
          %(@font-face { font-family: "#{font['family']}"; src: url("#{src}") format("#{font['format'] || 'woff2'}"); ) +
            %(font-weight: #{font['weight'] || 400}; font-style: #{font['style'] || 'normal'}; font-display: swap; }\n)
        end.join
      end
      public :fonts_css?

      # sitemap.xml and robots.txt, and warnings for pages that lack a title
      # or description. A site's own copies in its static files replace them.
      def write_discovery_files
        return if @dry_run || !seo.enabled?

        entries = @pages.map { |page| [seo_item(page), seo_metadata(page)] }
        seo.warn_about(entries)
        sitemap = stable? || @config.dig("seo", "index_versions") ? seo.sitemap_xml(entries) : nil
        (@outputdir + "sitemap.xml").write(sitemap) if sitemap
        robots = seo.robots_txt(copy_page: @config.enabled?("copy_page"))
        (@outputdir + "robots.txt").write(robots) if robots && stable?
      end

      def write_search_index
        items = []
        @pages.each do |page|
          case page.kind
          when :text
            items << { title: page.title, url: paths.url(page.path), content: plain_text(page.object.description).slice(0, 4000) }
          when :class
            klass = page.object
            items << { title: klass.full_name, url: paths.url(page.path), content: plain_text(klass.description).slice(0, 1000) }
            klass.method_list.each do |method|
              next unless method.display?

              separator = method.singleton ? "." : "#"
              items << { title: "#{klass.full_name}#{separator}#{method.name}", url: paths.url(method.path),
                         content: plain_text(method.description).slice(0, 600) }
            end
            klass.attributes.each do |attr|
              next unless attr.display?

              items << { title: "#{klass.full_name}##{attr.name}", url: paths.url(attr.path),
                         content: plain_text(attr.description).slice(0, 400) }
            end
          end
        end
        return if @dry_run

        json = JSON.generate(items)
        (@outputdir + "search.json").write(json)
        # The same index for browsers that open the files from disk, which
        # can't fetch search.json.
        (@outputdir + "search_index.js").write("window.RDOCPRESS_SEARCH_INDEX = #{json};\n")
      end

      # llms.txt, an index of the docs grouped as the sidebar groups them, and
      # llms-full.txt, every page's Markdown in one file: Jekyll VitePress's
      # LLM discovery files. A site's own copies in its static files replace
      # them.
      def write_llms_txt
        settings = @config["llms"]
        return if @dry_run || settings == false || (settings.is_a?(Hash) && settings["enabled"] == false)

        settings = settings.is_a?(Hash) ? settings : {}
        full = settings.fetch("full", true) != false
        groups = llms_groups
        return if groups.empty?

        site_title = settings["title"] || seo.site_title
        description = settings["description"] || @config["description"]
        header = ["# #{llms_heading(site_title)}", ""]
        header.push("> #{llms_text(description)}", "") if llms_text(description)

        areas = llms_areas(settings, groups)
        lines = header.dup
        intro = llms_intro(settings)
        lines.push(intro, "") if intro
        details = settings["details"].to_s.strip
        lines.push(details, "") unless details.empty?
        if areas.any?
          lines.push("## Documentation by Area", "")
          areas.each do |area|
            entry = "- [#{llms_heading(area['title'])}](#{llms_url("llms-#{area['id']}.txt")})"
            lines << (llms_text(area["description"]) ? "#{entry}: #{llms_text(area['description'])}" : entry)
          end
          lines << "- [Complete documentation](#{llms_url('llms-full.txt')}): Every page in one file." if full
          lines << ""
        elsif full
          lines.push("## Full Documentation", "",
                     "- [Complete documentation](#{llms_url('llms-full.txt')}): All canonical pages in one Markdown document.", "")
        end
        groups.each do |group_title, pages|
          lines.push("## #{llms_heading(group_title)}", "")
          pages.each do |page|
            entry = "- [#{llms_heading(llms_title(page)).gsub(/([\[\]])/, '\\\1')}](#{llms_link(page, settings)})"
            text = llms_text(seo_metadata(page)&.dig("description") || page_description(page))
            lines << (text ? "#{entry}: #{text}" : entry)
          end
          lines << ""
        end
        (@outputdir + "llms.txt").write("#{lines.join("\n").rstrip}\n")
        areas.each { |area| write_llms_area(area, settings, site_title) }
        return unless full

        lines = ["# #{llms_heading(site_title)} — Full Documentation", ""]
        lines.push("> #{llms_text(description)}", "") if llms_text(description)
        groups.flat_map(&:last).each do |page|
          content = strip_leading_title(@markdowns[page.path].to_s)
          content = llms_text(page_description(page)).to_s if content.empty?
          lines.push("---", "", "# #{llms_heading(llms_title(page))}", "",
                     "Canonical URL: #{llms_page_url(page)}", "", content, "")
        end
        (@outputdir + "llms-full.txt").write("#{lines.join("\n").rstrip}\n")
      end

      # The text after the title: llms.intro is Markdown, or the path of a
      # file that holds it. {version} in it becomes the version documented.
      def llms_intro(settings)
        value = settings["intro"].to_s
        return if value.strip.empty?

        path = File.expand_path(value, @base_dir.to_s)
        value = File.read(path) if !value.include?("\n") && File.file?(path)
        text = value.gsub("{version}", site_version.to_s).strip
        text.empty? ? nil : text
      end

      # A page's link in llms.txt: its Markdown copy when llms.markdown_links
      # is on and the page has one, else its address.
      def llms_link(page, settings)
        return llms_page_url(page) unless settings["markdown_links"] == true && @markdowns && @markdowns[page.path]

        llms_url(::Rdocpress::Paths.markdown(page.output))
      end

      # llms.areas: the full text split into one llms-<id>.txt file per area.
      # A page goes to the area its llms_area setting names, else to the
      # first area that lists its file name in pages or its collection in
      # collections, else to the last area. The home page and pages with
      # llms_area: false stay out. A string names a YAML file holding the
      # list.
      def llms_areas(settings, groups)
        raw = settings["areas"]
        raw = YAML.safe_load_file(File.expand_path(raw, @base_dir.to_s)) if raw.is_a?(String)
        areas = Array(raw).select { |area| area.is_a?(Hash) && area["id"] && area["title"] }
                          .map { |area| area.merge("items" => []) }
        return [] if areas.empty?

        groups.flat_map(&:last).each do |page|
          choice = page_settings(page)["llms_area"]
          next if page.path == "index.html" || choice == false

          area = areas.find { |candidate| candidate["id"].to_s == choice.to_s } if choice
          area ||= areas.find { |candidate| llms_area_member?(candidate, page) } || areas.last
          area["items"] << page
        end
        areas.reject { |area| area["items"].empty? }
      end

      def llms_area_member?(area, page)
        name = File.basename(page.edit_path.to_s, ".*")
        Array(area["pages"]).map(&:to_s).include?(name) || Array(area["collections"]).map(&:to_s).include?(page.collection.to_s)
      end

      def write_llms_area(area, settings, site_title)
        limit = Integer(settings.fetch("inline_limit", 100_000))
        lines = ["# #{llms_heading(site_title)}: #{llms_heading(area['title'])}", ""]
        lines.push("> #{llms_text(area['description'])}", "") if llms_text(area["description"])
        area["items"].each do |page|
          content = strip_leading_title(@markdowns[page.path].to_s)
          content = llms_text(page_description(page)).to_s if content.empty?
          content = "This page is too long to include here. Read it at #{llms_link(page, settings)}." if content.size > limit
          lines.push("---", "", "# #{llms_heading(llms_title(page))}", "", "Canonical URL: #{llms_page_url(page)}", "",
                     content, "")
        end
        (@outputdir + "llms-#{area['id']}.txt").write("#{lines.join("\n").rstrip}\n")
      end

      # [[title, [page]]]: the home page as Overview, then the sidebar's
      # groups in order, then any page left.
      def llms_groups
        eligible = @pages.select { |page| llms_page?(page) }
        by_path = eligible.to_h { |page| [page.path, page] }
        used = {}
        groups = []
        add = lambda do |group_title, pages|
          pages = pages.compact.reject { |page| used[page.path] }
          next if pages.empty?

          pages.each { |page| used[page.path] = true }
          groups << [group_title, pages]
        end
        add.call("Overview", [by_path["index.html"]])
        sidebar_groups.each do |group|
          paths = []
          walk = lambda do |nodes|
            nodes.each do |node|
              paths << node[:path] if node[:path]
              walk.call(node[:children]) if node[:children]
            end
          end
          walk.call(group[:items])
          add.call(group[:title], paths.map { |path| by_path[path] })
        end
        add.call("Pages", eligible)
        groups
      end

      def llms_page?(page)
        settings = page_settings(page)
        return false if settings["llms"] == false || seo.not_found?(paths.url(page.path))

        metadata = seo_metadata(page)
        robots = metadata&.dig("robots") || settings["robots"]
        return false if settings["noindex"] == true || robots.to_s.downcase.split(/[\s,]+/).intersect?(%w[noindex none])

        canonical = metadata&.dig("canonical_url")
        own = seo.absolute_url(page.kind == :home ? "" : paths.url(page.path))
        canonical.to_s.empty? || own.to_s.empty? || canonical == own
      end

      def llms_title(page)
        seo_metadata(page)&.dig("page_title") || page.title
      end

      def llms_page_url(page)
        seo_metadata(page)&.dig("canonical_url") || llms_url(page.kind == :home ? "" : paths.url(page.path))
      end

      # An address from the docs root, absolute when the site has a url.
      def llms_url(path)
        seo.absolute_url(path) || (path.empty? ? "./" : path)
      end

      def llms_heading(value)
        llms_text(value).to_s.gsub(/[\r\n#]+/, " ").strip
      end

      def llms_text(value)
        return nil if value.nil? || value == false

        text = CGI.unescapeHTML(value.to_s.gsub(/\[([^\]]+)\]\([^)]+\)/, '\\1').gsub(/<[^>]*>/, " ").gsub(/[`*~]/, "")
                                         .gsub(/\s+/, " ").strip)
        text.empty? ? nil : text
      end

      def strip_leading_title(markdown)
        markdown.to_s.sub(/\A\s*#\s+[^\n]+\n+/, "").sub(%r{\A\s*<h1(?:\s[^>]*)?>.*?</h1>\s*}mi, "")
                .sub(/\A\s*[^\n]+\n=+\s*\n+/, "").gsub(/\n{3,}/, "\n\n").strip
      end

      # Tags that sit inside a sentence: dropped without a space, so
      # "<code>x</code>." reads "x." rather than "x .".
      INLINE_TAG = %r{</?(?:a|abbr|b|code|em|i|kbd|mark|s|samp|small|span|strong|sub|sup|tt|u|var)\b[^>]*>}i

      def plain_text(html)
        CGI.unescapeHTML(html.to_s.gsub(INLINE_TAG, "").gsub(/<[^>]+>/, " ")).gsub(/\s+/, " ").strip
      end

      def copy_static
        return if @options.static_path.empty? || @dry_run

        @options.static_path.each do |path|
          # rdoc runs generators inside the output folder; .rdoc_options gives
          # paths from the project root.
          path = File.expand_path(path, @base_dir.to_s)
          unless File.directory?(path)
            FileUtils.cp_r(path, @outputdir)
            next
          end
          Dir.chdir(path) do
            Dir[File.join("**", "*")].each do |entry|
              destination = @outputdir + entry
              if File.directory?(entry)
                FileUtils.mkdir_p(destination)
              else
                FileUtils.mkdir_p(destination.dirname)
                FileUtils.cp(entry, destination)
              end
            end
          end
        end
      end
    end
  end
end
