#!/usr/bin/env ruby
# frozen_string_literal: true

# Converts RubyLLM's Jekyll docs (docs/ in a ruby_llm checkout) into plain
# RDoc Markdown and an .rdocpress.yml, once. Liquid is evaluated here, at
# conversion time, so the converted pages hold only Markdown and HTML.
#
#   ruby examples/ruby_llm/convert.rb ../ruby_llm-rdocpress

require "yaml"
require "json"
require "fileutils"
require "pathname"
require "cgi"
require "liquid"

ROOT = Pathname(ARGV.fetch(0)).expand_path
DOCS = ROOT + "docs"
SITE = YAML.safe_load_file(DOCS + "_config.yml", aliases: true)

COLLECTIONS = {
  "getting_started" => "getting-started",
  "core_features" => "core-features",
  "tools" => "tools",
  "advanced" => "advanced",
  "reference" => "reference",
  "compare" => "compare"
}.freeze

ALERTS = { "note" => "NOTE", "warning" => "WARNING", "tip" => "TIP", "important" => "IMPORTANT",
           "caution" => "CAUTION" }.freeze

$warnings = []

def warn_once(message)
  $warnings << message unless $warnings.include?(message)
end

# --- Data ------------------------------------------------------------------

def load_data
  data = {}
  Dir[DOCS.join("_data", "*.{yml,yaml,json}").to_s].each do |file|
    key = File.basename(file, ".*")
    data[key] = file.end_with?(".json") ? JSON.parse(File.read(file)) : YAML.safe_load_file(file, aliases: true)
  end
  data
end

DATA = load_data

def split_front_matter(text)
  return [{}, text] unless text.start_with?("---\n")

  _, front, body = text.split(/^---\s*$\n?/, 3)
  [YAML.safe_load(front, aliases: true, permitted_classes: [Date, Time]) || {}, body.to_s]
end

Page = Struct.new(:source, :target, :front, :body, :collection, :url, keyword_init: true) do
  def name = File.basename(source, ".*")
  def title = front["title"].to_s

  # Where rdoc writes this page, from the output root.
  def html_path
    return "index.html" if target == "docs/index.md"

    target.sub(/\.md\z/, "_md.html")
  end
end

def collect_pages
  pages = []
  COLLECTIONS.each do |collection, dir|
    Dir[DOCS.join("_#{collection}", "*.md").to_s].sort.each do |file|
      front, body = split_front_matter(File.read(file))
      name = File.basename(file, ".md")
      url = front["permalink"] || "/#{name}/"
      pages << Page.new(source: Pathname(file).relative_path_from(DOCS).to_s, target: "docs/#{dir}/#{name}.md",
                        front: front, body: body, collection: collection, url: url)
    end
  end
  %w[index.md about.md].each do |file|
    front, body = split_front_matter(File.read(DOCS + file))
    pages << Page.new(source: file, target: "docs/#{file}", front: front, body: body, collection: nil,
                      url: front["permalink"] || "/#{File.basename(file, '.md')}/")
  end
  pages
end

PAGES = collect_pages
BY_SOURCE = PAGES.to_h { |page| [page.source, page] }
BY_URL = PAGES.to_h { |page| [page.url, page] }

# --- Liquid, evaluated once -------------------------------------------------

LINK = "\u0001LINK:"
URL = "\u0001URL:"
STOP = "\u0002"

module JekyllFilters
  def relative_url(input) = "#{URL}#{input}#{STOP}"
  def absolute_url(input) = "#{SITE['url']}#{input}"
  def markdownify(input) = input.to_s
  def jsonify(input) = JSON.generate(input)
  def slugify(input) = input.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")

  def where(input, key, value)
    Array(input).select { |item| item.respond_to?(:[]) && item[key].to_s == value.to_s }
  end
end

class LinkTag < Liquid::Tag
  def initialize(name, markup, options)
    super
    @path = markup.strip
  end

  def render(_context) = "#{LINK}#{@path}#{STOP}"
end

# Jekyll's include: {% include file.html key=value other="text" %}
class JekyllInclude < Liquid::Tag
  def initialize(name, markup, options)
    super
    @file, @params = markup.strip.split(/\s+/, 2)
  end

  def render(context)
    params = {}
    @params.to_s.scan(/(\w+)=(?:"([^"]*)"|'([^']*)'|(\S+))/) do |key, double, single, variable|
      params[key] = double || single || (variable == "true" ? true : variable == "false" ? false : context[variable])
    end
    source = File.read(DOCS.join("_includes", @file))
    html = context.stack({ "include" => params }) do
      Liquid::Template.parse(source).render!(context)
    end
    # RDoc's Markdown passes HTML through only in blocks it knows, like <div>.
    "<div>\n#{html.strip}\n</div>"
  end
end

Liquid::Template.register_filter(JekyllFilters)
Liquid::Template.register_tag("link", LinkTag)
Liquid::Template.register_tag("include", JekyllInclude)

def liquid_site
  site = SITE.dup
  site["data"] = DATA
  site["docs_unreleased"] = false
  # jekyll-vitepress build adds the version entries; the 1.x docs stay on rubyllm.com.
  site["data"] = DATA.merge("versions" => { "items" => [{ "id" => "v1", "url" => "#{SITE['url']}/v1/" }] })
  site["description"] = Liquid::Template.parse(SITE["description"].to_s).render!("site" => SITE)
  site
end

LIQUID_SITE = liquid_site

def evaluate(text, page)
  page_vars = page.front.merge("url" => page.url, "collection" => page.collection)
  page_vars["description"] = evaluate_string(page.front["description"].to_s)
  Liquid::Template.parse(text).render!({ "site" => LIQUID_SITE, "page" => page_vars },
                                       { strict_variables: false })
end

def evaluate_string(text)
  Liquid::Template.parse(text.to_s).render!("site" => LIQUID_SITE)
end

# --- Links -----------------------------------------------------------------

def relative(from_file, to_file)
  Pathname(to_file).relative_path_from(Pathname(from_file).dirname).to_s
end

# A site URL as the page it names, or nil.
def page_for_url(url)
  path = url.sub(/[#?].*\z/, "")
  path = "#{path}/" unless path.end_with?("/") || File.extname(path) != ""
  BY_URL[path]
end

# Heading ids: kramdown keeps underscores, RDoc keeps only letters, digits
# and hyphens. Maps each heading's kramdown id to RDoc's.
def heading_ids(page)
  @heading_ids ||= {}
  @heading_ids[page.source] ||= begin
    fenced = false
    page.body.lines.each_with_object({}) do |line, ids|
      fenced = !fenced if line.match?(/\A\s*```/)
      next if fenced || !(match = line.match(/\A#+\s+(.+?)\s*#*\s*\z/))

      text = match[1].gsub("{{ page.title }}", page.title).gsub(/[`*]/, "").gsub(/\[([^\]]*)\]\([^)]*\)/, '\\1')
      kramdown = text.downcase.gsub(/[^\p{Word}\- ]/u, "").tr(" ", "-")
      ids[kramdown] = text.downcase.gsub(/[^a-z0-9 \-]/, "").tr(" ", "-")
    end
  end
end

def fix_anchor(page, anchor)
  return anchor if anchor.empty?

  "##{heading_ids(page).fetch(anchor.delete_prefix('#'), anchor.delete_prefix('#'))}"
end

def resolve(kind, target, page, markdown_context)
  anchor = target[/#.*\z/].to_s
  path = target.sub(/#.*\z/, "")
  if kind == :link
    linked = BY_SOURCE[path]
    unless linked
      warn_once("#{page.source}: no page for {% link #{path} %}")
      return target
    end
    anchor = fix_anchor(linked, anchor)
    return markdown_context ? relative(page.target, linked.target) + anchor : relative(page.html_path, linked.html_path) + anchor
  end

  if (match = path.match(%r{\A/api/(.+)\.html\z}))
    return "rdoc-ref:#{match[1].gsub('/', '::')}" if markdown_context && anchor.empty?

    return relative(page.html_path, "#{match[1]}.html") + anchor
  end
  return "rdoc-ref:RubyLLM" if markdown_context && path == "/api/" && anchor.empty?
  if (match = path.match(%r{\A/api/(.*)\z}))
    # rdocpress writes a Markdown copy beside each class page, and the class
    # list is in llms.txt.
    rest = { "" => "RubyLLM.html", "index.md" => "llms.txt" }.fetch(match[1], match[1])
    return relative(page.html_path, rest) + anchor
  end
  if (linked = page_for_url(path))
    anchor = fix_anchor(linked, anchor)
    return markdown_context ? relative(page.target, linked.target) + anchor : relative(page.html_path, linked.html_path) + anchor
  end

  relative(page.html_path, static_path(path)) + anchor
end

# Static files move to docs/public, which rdoc copies to the site root as it
# stands, so they keep their addresses: /assets/images/logo.svg stays there.
def static_path(path)
  path.delete_prefix("/")
end

def resolve_links(text, page)
  text = text.gsub(/\]\(#([^)\s]+)\)/) { "](#{fix_anchor(page, "##{Regexp.last_match(1)}")})" }
  text.gsub(/(\]\()?\u0001(LINK|URL):([^\u0002]*)\u0002(#[\w-]+)?/) do
    markdown_context = !Regexp.last_match(1).nil?
    kind = Regexp.last_match(2) == "LINK" ? :link : :url
    "#{Regexp.last_match(1)}#{resolve(kind, "#{Regexp.last_match(3)}#{Regexp.last_match(4)}", page, markdown_context)}"
  end
end

# Absolute links to the site's own pages, written as plain Markdown links.
def resolve_site_links(text, page)
  text.gsub(%r{\]\((/[^)\s]*)\)}) do
    target = Regexp.last_match(1)
    "](#{resolve(:url, target, page, true)})"
  end
end

# --- Markdown --------------------------------------------------------------

IAL = /\A\s*\{:\s*([^}]*)\}\s*\z/

def parse_ial(text)
  classes = text.scan(/\.([\w-]+)/).flatten
  attributes = text.scan(/([\w-]+)="([^"]*)"/).to_h
  [classes, attributes]
end

# Code blocks inside raw HTML: RDoc leaves Markdown in HTML alone, so they
# become <pre> elements, carrying their kramdown classes and attributes.
def fences_to_pre(text)
  lines = text.lines
  out = []
  index = 0
  while index < lines.length
    line = lines[index]
    if (open = line.match(/\A(\s*)```(\w*)\s*\z/))
      body = []
      index += 1
      while index < lines.length && !lines[index].match?(/\A\s*```\s*\z/)
        body << lines[index]
        index += 1
      end
      index += 1
      classes = [open[2].empty? ? "text" : open[2]]
      attributes = {}
      if index < lines.length && (ial = lines[index].match(IAL))
        extra, attributes = parse_ial(ial[1])
        classes.concat(extra)
        index += 1
      end
      attrs = attributes.map { |key, value| %( #{key}="#{CGI.escapeHTML(value)}") }.join
      code = CGI.escapeHTML(body.join.chomp)
      out << %(#{open[1]}<pre class="#{classes.join(' ')}"#{attrs}>#{code}</pre>\n)
      next
    end
    out << line
    index += 1
  end
  out.join
end

def blockquote(lines, kind)
  quoted = lines.map { |line| line.start_with?(">") ? line : "> #{line}".sub(/> \n\z/, ">\n") }
  ["> [!#{kind}]\n", *quoted]
end

def convert_ials(text, page)
  lines = text.lines
  out = []
  fenced = false
  lines.each do |line|
    fenced = !fenced if line.match?(/\A\s*```/)
    if fenced || !(ial = line.match(IAL))
      out << line
      next
    end

    classes, = parse_ial(ial[1])
    alert = classes.map { |name| ALERTS[name] }.compact.first
    if alert
      start = out.length
      start -= 1 while start.positive? && !out[start - 1].strip.empty?
      block = out.slice!(start..)
      out.concat(blockquote(block, alert))
    elsif classes.include?("label")
      # A label under a heading: a badge on its own line.
      previous = out.pop.to_s.strip
      out << %(<p><span class="VPBadge #{classes.include?('label-green') ? 'tip' : 'info'}">#{CGI.escapeHTML(previous)}</span></p>\n)
    elsif ial[1].include?("toc")
      # Kramdown's generated contents list: the theme shows its own outline.
      out.pop while out.last && (out.last.strip.empty? || out.last.match?(/\A\s*[*\d.]+\s+TOC\s*\z/) || out.last.match?(/\A## .*Table of contents/i))
      out << "\n"
    elsif classes.include?("fs-6")
      # The lead paragraph: HTML, with its classes, since Markdown can't carry them.
      start = out.length
      start -= 1 while start.positive? && !out[start - 1].strip.empty?
      text = out.slice!(start..).join.strip
      text = CGI.escapeHTML(text).gsub(/`([^`]+)`/, '<code>\\1</code>')
      out << %(<p class="#{classes.join(' ')}">#{text}</p>\n)
    elsif (classes - %w[d-inline-block no_toc text-delta]).empty?
      # Lead paragraph and layout classes have no Markdown form.
    else
      warn_once("#{page.source}: dropped {: #{ial[1].strip} }")
    end
  end
  out.join
end

# A page written in HTML: RDoc passes it through as one <div> block.
def html_only?(text)
  outside = text.gsub(%r{<pre\b.*?</pre>}m, "")
  outside.lstrip.start_with?("<") && outside.lines.none? { |line| line.match?(/\A(#|\* |- |\d+\. |```|> )|\]\(/) }
end

# Settings pages read that change between releases, such as the model each
# example uses, stay live: the converted page reads them with ERB.
LIVE_SETTING = /\{\{-?\s*site\.((?:models|hosted_agents)\.\w+|provider_count|gem_version)\s*-?\}\}/

def erb_page?(page)
  page.body.match?(LIVE_SETTING)
end

def convert_page(page)
  body = page.body
  body = body.gsub(LIVE_SETTING) { "\u0003#{Regexp.last_match(1)}\u0004" } if erb_page?(page)
  text = evaluate(body, page)
  text = convert_ials(text, page) unless page.source == "index.md"
  text = fences_to_pre(text) if page.source == "index.md" || text.include?('markdown="1"')
  text = text.gsub(/\s+markdown="1"/, "")
  text = resolve_links(text, page)
  text = resolve_site_links(text, page)
  text = text.gsub(/\[([^\]]+)\]\(((?:\.\.\/)+(?:[A-Z]\w*\/)*[A-Z]\w*\.md|(?:\.\.\/)+llms\.txt)\)/) do
    %(<a href="#{Regexp.last_match(2)}">#{Regexp.last_match(1)}</a>)
  end
  text = text.gsub(/\n{3,}/, "\n\n").sub(/\A\s+/, "")
  text = "<div>\n#{text}\n</div>\n" if html_only?(text)
  if (left = text[/\{[{%][^\n]{0,60}/])
    warn_once("#{page.source}: Liquid left: #{left}")
  end
  return text unless erb_page?(page)

  # ERB already in the page, such as Rails views in code blocks, stays text.
  text.gsub("<%", "<%%").gsub(/\u0003([\w.]+)\u0004/) { "<%= site.#{Regexp.last_match(1)} %>" }
end

# --- Sidebar and settings --------------------------------------------------

def nav_order(page)
  value = page.front["nav_order"]
  [value.nil? ? 1 : 0, value.to_f, page.title.downcase]
end

def sidebar
  DATA.fetch("sidebar").map do |group|
    docs = PAGES.select { |page| page.collection == group["collection"] && !page.front["nav_exclude"] }
    nodes = docs.sort_by { |page| nav_order(page) }.map { |page| [page, { "page" => page.target, "title" => page.title }] }
    by_title = nodes.to_h { |page, node| [page.title, node] }
    roots = []
    nodes.each do |page, node|
      parent = by_title[page.front["parent"].to_s]
      if parent
        (parent["children"] ||= []) << node
      else
        roots << node
      end
    end
    roots.each { |node| simplify(node) }
    { "title" => group["title"], "collection" => group["collection"], "pages" => roots }
  end + [{ "title" => "API Reference", "api" => true, "collapsed" => true }]
end

# A page's title comes from its first heading; pages written in HTML name it here.
def simplify(node)
  Array(node["children"]).each { |child| simplify(child) }
  node.delete("title") if File.read(ROOT + node["page"]).start_with?("# ")
  node.replace({ "page" => node["page"] }.merge(node.except("page")))
end

# Each page's own settings, under pages: by file, with Jekyll front matter
# names: the home page's hero, the permalinks rubyllm.com has for a few pages,
# jekyll-redirect-from's old addresses, descriptions, and full-width layouts.
def page_settings
  PAGES.to_h do |page|
    settings = {}
    settings["permalink"] = page.url unless page.target == "docs/index.md" || page.url == "/#{page.name}/"
    redirects = Array(page.front["redirect_from"])
    settings["redirect_from"] = redirects unless redirects.empty?
    settings["description"] = evaluate_string(page.front["description"]) if page.front["description"]
    if page.front["seo"].is_a?(Hash)
      settings["seo"] = page.front["seo"].transform_values { |value| value.is_a?(String) ? evaluate_string(value) : value }
    end
    settings["layout"] = "page" if %w[models coverage].include?(page.front["layout"])
    settings["erb"] = true if erb_page?(page)
    %w[social_card llms_area turbo].each { |key| settings[key] = page.front[key] if page.front.key?(key) }
    %w[stylesheets scripts].each do |key|
      settings[key] = Array(page.front[key]).map { |path| static_path(path) } if page.front[key]
    end
    settings.merge!(home_settings) if page.target == "docs/index.md"
    [page.target, settings]
  end.reject { |_, settings| settings.empty? }
end

# Guides at /:name/, and the API under /api/ as RDoc wrote it before.
def urls
  { "pages" => ":name/", "api" => "api/:path" }
end

# The old API index.
def redirects
  { "api/" => "RubyLLM", "api/index.html" => "RubyLLM" }
end

def navigation
  DATA.fetch("navigation").map do |item|
    url = item["url"].to_s
    entry = { "title" => item["title"] }
    entry["url"] =
      if url.start_with?("http")
        url
      elsif url == "/api/"
        "RubyLLM.html"
      elsif (page = page_for_url(url))
        page.html_path
      else
        url
      end
    collections = Array(item["collections"])
    collections << "api" if url == "/api/"
    entry["collections"] = collections unless collections.empty?
    entry
  end
end

def home_settings
  page = BY_SOURCE.fetch("index.md")
  hero = page.front.fetch("hero").transform_values { |value| value.is_a?(String) ? evaluate_string(value) : value }
  hero["actions"] = Array(hero["actions"]).map do |action|
    action.merge("link" => resolve(:url, action["link"], page, false))
  end
  settings = { "layout" => "home", "hero" => hero }
  settings["features"] = page.front["features"] if page.front["features"]
  settings
end

def theme_setting(*keys)
  SITE.dig("jekyll_vitepress", *keys)
end

# Jekyll VitePress's settings as they are, with paths and links made to fit
# the converted docs. Build hooks and versions stay out until the API and
# social card scripts run on rdoc's output.
def settings
  theme = SITE.fetch("jekyll_vitepress")
  config = {
    "title" => SITE["title"],
    "description" => LIQUID_SITE["description"],
    "tagline" => SITE["tagline"],
    "url" => SITE["url"],
    "lang" => SITE["lang"],
    "locale" => SITE["locale"],
    "repository" => SITE["repository"]
  }
  %w[twitter social author gem_version provider_count models hosted_agents].each do |key|
    config[key] = SITE[key] if SITE.key?(key)
  end
  branding = theme["branding"].dup
  branding["logo"] = branding["logo"].to_h { |key, value| [key, key.match?(/default|light|dark|favicon/) ? static_path(value) : value] }
  config["branding"] = branding
  %w[seo llms typography tokens syntax github_star gem_downloads github_trending github_sponsor footer doc_footer
     last_updated labels behavior].each do |key|
    config[key] = theme[key] if theme.key?(key)
  end
  # Without generated social cards the image they would draw is missing.
  config["seo"] = config["seo"].except("image") if config["seo"] && !config.dig("seo", "social_cards")
  if (cards = config.dig("seo", "social_cards")).is_a?(Hash) && cards["fonts"]
    # Font files are named from docs/, rdoc runs from the project root.
    fonts = cards["fonts"].transform_values do |font|
      font.is_a?(Hash) && font["file"] ? font.merge("file" => "docs/#{font['file']}") : font
    end
    config["seo"] = config["seo"].merge("social_cards" => cards.merge("fonts" => fonts))
  end
  config["llms"] = llms_settings(config["llms"]) if config["llms"].is_a?(Hash)
  if config.dig("seo", "publisher", "logo")
    config["seo"]["publisher"] = config["seo"]["publisher"].merge("logo" => static_path(config["seo"]["publisher"]["logo"]))
  end
  config["syntax"] = config["syntax"].merge("file" => "docs/rouge_themes.rb") if File.exist?(ROOT + "docs/rouge_themes.rb")
  config["edit_link"] = theme["edit_link"].merge("pattern" => "https://github.com/#{SITE['repository']}/edit/main/:path")
  config["navigation"] = navigation
  config["social_links"] = Array(DATA["social_links"]).map { |link| { "icon" => link["icon"], "url" => link["url"], "label" => link["label"] } }
  config["sidebar"] = sidebar
  config["urls"] = urls
  config["redirects"] = redirects
  config["pages"] = page_settings
  %w[stylesheets scripts].each do |key|
    config[key] = Array(theme[key]).map { |path| static_path(path) } if theme[key]
  end
  config["analytics"] = theme["analytics"] if theme["analytics"]
  if (favicon = branding["favicon"]).is_a?(Hash)
    branding["favicon"] = favicon.to_h do |key, value|
      next [key, value] if key == "app_title"

      [key, value.is_a?(Hash) ? value.merge("path" => static_path(value["path"])) : static_path(value)]
    end
  end
  config
end

# llms settings with the intro's Liquid rendered into .rdocpress/llms_intro.md,
# which rdoc doesn't document, and areas named by data file given inline.
def llms_settings(llms)
  llms = llms.dup
  if (intro = llms["intro"]) && !intro.include?("\n") && File.file?(DOCS + intro)
    text = Liquid::Template.parse(File.read(DOCS + intro)).render!("site" => LIQUID_SITE).strip
    target = ROOT + ".rdocpress" + "llms_intro.md"
    target.dirname.mkpath
    target.write("#{text}\n")
    llms["intro"] = ".rdocpress/llms_intro.md"
  end
  llms["areas"] = DATA[llms["areas"]] if llms["areas"].is_a?(String)
  # The Jekyll site builds its API reference apart; here it is part of the
  # docs, so it gets an area of its own instead of joining the last one.
  if llms["areas"].is_a?(Array)
    api = { "id" => "api", "title" => "API reference",
            "description" => "Every public class and module, with its methods and attributes.", "collections" => ["api"] }
    # Before the last area, which takes the pages no area lists.
    llms["areas"] = llms["areas"].dup.insert(-2, api) unless llms["areas"].any? { |area| area["id"] == "api" }
  end
  llms
end

# The site's own head additions, without the theme include's Liquid.
def head_html
  source = File.read(DOCS.join("_includes", "jekyll_vitepress", "head_end.html"))
  source = source.gsub(/\{%-? *if .*?%\}.*?\{%-? *endif *-?%\}\n?/m, "")
  page = BY_SOURCE.fetch("index.md")
  html = resolve_links(Liquid::Template.parse(source).render!("site" => LIQUID_SITE, "page" => {}), page)
  html.lines.reject { |line| line.match?(/rubyllm-overrides\.css/) }.join.gsub(/\n{2,}/, "\n").strip
end

# --- Write -----------------------------------------------------------------

PAGES.each do |page|
  target = ROOT + page.target
  target.dirname.mkpath
  target.write(convert_page(page))
end

COLLECTIONS.each_key { |collection| FileUtils.rm_rf(DOCS + "_#{collection}") }
FileUtils.rm_f(DOCS + "about.md") if PAGES.none? { |page| page.target == "docs/about.md" }

# rdoc's own settings: main page, static files and what to leave out.
rdoc_options = (ROOT + ".rdoc_options").exist? ? YAML.safe_load_file(ROOT + ".rdoc_options") : {}
rdoc_options.delete("footer_content")
# rdocpress build picks its generator itself, and RubyLLM's own bundle, which
# runs rdoc --coverage-report in CI, has no rdocpress to name.
rdoc_options.delete("generator_name")
rdoc_options["main_page"] = "docs/index.md"
PUBLIC = DOCS + "public"
PUBLIC.mkpath
[DOCS + "assets", *DOCS.glob("*.json"), *DOCS.glob("*.txt")].select(&:exist?).each do |path|
  FileUtils.mv(path, PUBLIC + path.basename)
end
rdoc_options["static_path"] = ["docs/public", "lib/ruby_llm/models.json"]
rdoc_options["exclude"] = Array(rdoc_options["exclude"]) + ["docs/(public|bin|_[a-z_]+)/", "docs/(Gemfile|rouge_themes\\.rb)"]
rdoc_options["autolink_excluded_words"] = ["RubyLLM"]
(ROOT + ".rdoc_options").write(YAML.dump(rdoc_options))

(ROOT + ".rdocpress").mkpath
(ROOT + ".rdocpress" + "head_end.html").write("#{head_html}\n")
(ROOT + ".rdocpress.yml").write("# rdocpress settings for RubyLLM's docs.\n#{YAML.dump(settings).sub(/\A---\n/, '')}")

warn $warnings.join("\n") unless $warnings.empty?
puts "Converted #{PAGES.length} pages."
