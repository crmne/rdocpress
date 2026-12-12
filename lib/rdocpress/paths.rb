# frozen_string_literal: true

require "nokogiri"
require "pathname"

module Rdocpress
  # Where pages are written, and the links between them.
  #
  # RDoc names a page's file after its source (docs/chat.md becomes
  # docs/chat_md.html, RubyLLM::Chat becomes RubyLLM/Chat.html) and writes every
  # link in a comment relative to that name. With the urls setting, rdocpress
  # writes pages elsewhere (chat/index.html, shown as chat/), so links written
  # for RDoc's names are rewritten here for the new ones.
  class Paths
    # Every place a page names another file by a relative path.
    LINK_ATTRIBUTES = [
      ["a[href]", "href"], ["link[href]", "href"], ["script[src]", "src"], ["img[src]", "src"],
      ["source[src]", "src"], ["video[src]", "src"], ["video[poster]", "poster"],
      ['meta[name="rdocpress-root"]', "content"], ["[data-url]:not(#vp-page-state)", "data-url"],
      ["[data-search-index-url]", "data-search-index-url"]
    ].freeze

    # +outputs+ maps RDoc's path for a page to the path rdocpress writes it
    # to. With +folders+, links to an index.html show its folder (chat/),
    # which needs a web server: browsers opening the files from disk show a
    # folder's listing.
    def initialize(outputs = {}, folders: false)
      @outputs = outputs
      @folders = folders
    end

    # The file a page is written to, given RDoc's path for it.
    def output(source_path)
      @outputs.fetch(source_path, source_path)
    end

    def folders? = @folders

    def moved?
      !@outputs.empty?
    end

    # The Markdown copy of the page written to +output+: chat/index.html has
    # chat.md beside its folder, as llms.txt sites do.
    def self.markdown(output)
      return "index.md" if output == "index.html"
      return "#{output.delete_suffix('/index.html')}.md" if output.end_with?("/index.html")

      output.sub(/\.html\z/, ".md")
    end

    # How a link names an output file: chat/index.html is chat/.
    def self.pretty(path)
      return path unless path.end_with?("index.html") && (path == "index.html" || path.end_with?("/index.html"))

      path.delete_suffix("index.html")
    end

    # A link from the page written to +from_output+ to the output file
    # +to_output+, which may carry an #anchor.
    def self.relative(from_output, to_output, folders: true)
      target, anchor = to_output.split("#", 2)
      from_dir = File.dirname(from_output)
      relative = Pathname.new(target).relative_path_from(Pathname.new(from_dir)).to_s
      relative = "index.html" if relative == "."
      relative = pretty(relative) if folders
      relative = "./" if relative.empty?
      anchor ? "#{relative}##{anchor}" : relative
    end

    # A link from the page written to +from_output+ to the page RDoc calls
    # +source_path+ (with any #anchor).
    def href(from_output, source_path)
      target, anchor = source_path.to_s.split("#", 2)
      href = self.class.relative(from_output, output(target), folders: @folders)
      anchor ? "#{href}##{anchor}" : href
    end

    # The path from the site root a link to this page shows (chat/), with
    # any #anchor kept.
    def url(source_path)
      target, anchor = source_path.to_s.split("#", 2)
      url = output(target)
      url = self.class.pretty(url) if @folders
      anchor ? "#{url}##{anchor}" : url
    end

    # The page's HTML, which RDoc and the templates wrote for the page at
    # +from_source+, with its relative links rewritten for its file at
    # +from_output+.
    def relink_html(html, from_source:, from_output:)
      return html if from_source == from_output && !moved?

      document = Nokogiri::HTML5(html)
      relink(document, from_source: from_source, from_output: from_output)
      document.to_html
    end

    def relink(node, from_source:, from_output:)
      LINK_ATTRIBUTES.each do |selector, attribute|
        node.css(selector).each do |element|
          element[attribute] = rewrite(element[attribute], from_source, from_output)
        end
      end
      node
    end

    def rewrite(value, from_source, from_output)
      return value if value.nil? || value.empty? || value.start_with?("#", "/") || value.match?(%r{\A[a-z][a-z0-9+.-]*:}i)

      rest, anchor = value.split("#", 2)
      target, query = rest.split("?", 2)
      source = resolve(target, from_source)
      return value unless source
      return value if from_source == from_output && !@outputs.key?(source)

      # Above the docs root, such as another version's docs: the same path
      # from the root, from the page's new folder.
      if source.start_with?("../")
        depth = File.dirname(from_output).split("/").count { |part| part != "." }
        href = ("../" * depth) + source
        href += "?#{query}" if query
        return anchor ? "#{href}##{anchor}" : href
      end

      href = self.class.relative(from_output, output(source), folders: @folders)
      href += "?#{query}" if query
      anchor ? "#{href}##{anchor}" : href
    end

    private

    # The path from the site root that +target+, a link on the page at
    # +from_source+, points at. A path above the root starts with ../.
    def resolve(target, from_source)
      parts = File.dirname(from_source).split("/").reject { |part| part == "." }
      above = 0
      target.split("/").each do |part|
        case part
        when "", "." then next
        when ".." then parts.empty? ? above += 1 : parts.pop
        else parts << part
        end
      end
      if above.positive?
        rest = parts.join("/")
        rest += "/" if target.end_with?("/") && !rest.empty?
        return ("../" * above) + rest
      end
      path = parts.join("/")
      path = "#{path}/index.html" if target.end_with?("/") && !path.empty?
      path.empty? ? "index.html" : path
    end
  end
end
