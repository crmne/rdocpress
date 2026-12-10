# frozen_string_literal: true

require "erb"
require "fileutils"
require "json"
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

module RDoc
  module Generator
    # Writes VitePress-style documentation: `rdoc -f rdocpress`.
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

      attr_reader :store, :options, :config, :classes, :files, :base_dir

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
        @pages.each { |page| write_page(page) }
        write_redirects
        write_search_index
        write_llms_txt
        copy_static
      end

      def title
        @config.title(@options.title || "Documentation")
      end

      def main_page
        @main_page ||= @files.find { |file| file.full_name == @options.main_page }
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
        @paths ||= ::Rdocpress::Paths.new(page_outputs, folders: @config["urls"].is_a?(Hash))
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
        guides = text_pages.map(&:full_name)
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

      def home?
        !@config.home.nil?
      end

      def page_title(file)
        @page_titles ||= {}
        @page_titles[file.full_name] ||=
          if file == main_page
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
                            full_width: Array(@config["full_width"]).include?(file.full_name))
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

      # RDoc's path for each page that the urls setting moves, and the file it
      # is written to instead:
      #
      #   urls:
      #     pages: ":name/"     # docs/getting-started/chat.md -> chat/
      #     api: "api/:path"    # RubyLLM::Chat -> api/RubyLLM/Chat.html
      #     overrides:
      #       docs/compare/ai-sdk.md: compare/ai-sdk/
      #
      # In a pattern, :path is the page's source file or class path without
      # its extension (docs/getting-started/chat, RubyLLM/Chat) and :name its
      # last part. A
      # pattern ending in / makes a folder with an index.html, shown as chat/.
      def page_outputs
        settings = @config["urls"].is_a?(Hash) ? @config["urls"] : {}
        overrides = settings["overrides"].is_a?(Hash) ? settings["overrides"] : {}
        outputs = {}
        taken = {}
        add = lambda do |source, pattern, full_name, name|
          next unless (pattern = overrides[full_name] || pattern)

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

      # Pages at old addresses that send readers on to the new ones:
      #
      #   redirects:
      #     guides/chat/: docs/getting-started/chat.md
      #     api/: RubyLLM
      #
      # The target is a page's file, a class or module, or a URL.
      def write_redirects
        redirects = @config["redirects"]
        return unless redirects.is_a?(Hash) && !@dry_run

        written = @pages.map(&:output).to_set
        redirects.each do |from, to|
          from = from.to_s.delete_prefix("/")
          file = from.empty? || from.end_with?("/") || File.extname(from).empty? ? "#{from.chomp('/')}/index.html" : from
          file = file.delete_prefix("/")
          if written.include?(file)
            warn "rdocpress: not redirecting #{from}, a page is written there"
            next
          end
          target = redirect_target(to.to_s)
          unless target
            warn "rdocpress: no page #{to} to redirect #{from} to"
            next
          end
          href = target.match?(%r{\A[a-z][a-z0-9+.-]*:}i) ? target : ::Rdocpress::Paths.relative(file, target, folders: paths.folders?)
          out = @outputdir + file
          out.dirname.mkpath
          out.write(redirect_html(href, target))
        end
      end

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

        js = "window.RDOCPRESS_SEARCH_INDEX = #{JSON.generate(items)};\n"
        (@outputdir + "search_index.js").write(js)
      end

      def write_llms_txt
        return if @dry_run

        lines = ["# #{title}", ""]
        description = @config["description"]
        lines << "> #{description}" << "" if description
        unless text_pages.empty?
          lines << "## Guides" << ""
          text_pages.each { |file| lines << "- [#{page_title(file)}](#{::Rdocpress::Paths.markdown(paths.output(file.path))})" }
          lines << ""
        end
        unless api_classes.empty?
          lines << "## API" << ""
          api_classes.each do |klass|
            summary = plain_text(klass.description)[/\A[^.]*\./].to_s.strip
            lines << "- [#{klass.full_name}](#{::Rdocpress::Paths.markdown(paths.output(klass.path))})#{": #{summary}" unless summary.empty?}"
          end
          lines << ""
        end
        (@outputdir + "llms.txt").write(lines.join("\n"))
      end

      def plain_text(html)
        CGI.unescapeHTML(html.to_s.gsub(/<[^>]+>/, " ")).gsub(/\s+/, " ").strip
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
