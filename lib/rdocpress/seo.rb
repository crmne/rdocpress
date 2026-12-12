# frozen_string_literal: true

require "cgi/escape"
require "json"
require "time"
require "uri"

module Rdocpress
  # Search engine and link preview metadata, sitemap.xml and robots.txt, as
  # Jekyll VitePress makes them: a port of its SEO module, reading RDoc's
  # pages instead of Jekyll's. The head, the JSON-LD graph, the sitemap and
  # robots.txt share one canonical URL resolver.
  class SEO
    DEFAULT_ROBOTS = "index,follow,max-image-preview:large,max-snippet:-1,max-video-preview:-1"
    ARTICLE_TYPES = %w[Article BlogPosting NewsArticle TechArticle].freeze
    VERIFICATION_NAMES = {
      "google" => "google-site-verification",
      "bing" => "msvalidate.01",
      "yandex" => "yandex-verification",
      "baidu" => "baidu-site-verification",
      "facebook" => "facebook-domain-verification"
    }.freeze
    SOFTWARE_FIELDS = {
      "repository" => "codeRepository", "language" => "programmingLanguage",
      "runtime" => "runtimePlatform", "license" => "license", "version" => "softwareVersion",
      "keywords" => "keywords", "category" => "applicationCategory", "operating_system" => "operatingSystem"
    }.freeze

    # What SEO needs from a page: +url+ is its address from the docs root
    # (chat/), +data+ its settings from pages:, +ancestors+ the [title, url]
    # of the sidebar entries above it, +modified+ its last commit time.
    Item = Struct.new(:url, :title, :description, :data, :home, :ancestors, :modified, :source, keyword_init: true)

    attr_reader :config

    # +site+ answers config, title, root_url (the docs root's absolute URL,
    # with baseurl and the version's path, or nil without a url), stable?
    # and version_label.
    def initialize(site)
      @site = site
      @config = site.config
      @warned = {}
    end

    def enabled?
      value = @config["seo"]
      value != false && !(value.is_a?(Hash) && value["enabled"] == false)
    end

    def settings
      value = @config["seo"]
      value.is_a?(Hash) ? value : {}
    end

    def page_config(item)
      value = item.data["seo"]
      return false if value == false

      value.is_a?(Hash) ? value : {}
    end

    # The metadata for one page, as the head template and sitemap use it; nil
    # when SEO is off for the site or the page.
    def metadata_for(item)
      return nil unless enabled?

      page_config = page_config(item)
      return nil if page_config == false

      plain_site_title = site_title
      versioned_site_title = @site.version_label ? "#{plain_site_title} #{@site.version_label}" : plain_site_title
      page_title = clean_text(page_config["title"] || item.title || plain_site_title)
      full_title = exact_title_for(page_config, page_title) ||
                   (page_title == plain_site_title ? versioned_site_title : full_title_for(page_title, versioned_site_title))
      description = clean_text(page_config["description"] || item.description || @config["description"])
      canonical = canonical_url(page_config["canonical_url"] || item.data["canonical_url"] || item.url)
      locale = clean_text(item.data["locale"] || item.data["lang"] || @config["locale"] || @config["lang"]) || "en-US"
      image = image_for(item, page_config)
      author = author_for(item, page_config)
      schema_type = schema_type_for(item, page_config)
      dates = dates_for(item, page_config)

      metadata = {
        "title" => full_title,
        "page_title" => page_title,
        "share_title" => clean_text(page_config["share_title"]) || (@site.stable? ? page_title : full_title),
        "description" => description,
        "share_description" => clean_text(page_config["share_description"]) || description,
        "canonical_url" => canonical,
        "locale" => locale.tr("-", "_"),
        "language" => locale.tr("_", "-"),
        "robots" => robots_for(item, page_config),
        "og_type" => ARTICLE_TYPES.include?(schema_type) ? "article" : "website",
        "image" => image,
        "author" => author,
        "twitter" => twitter_for(item, author),
        "facebook" => hash_value(@config["facebook"]),
        "verifications" => verifications,
        "alternates" => alternates_for(item, page_config),
        "date_published" => dates["published"],
        "date_modified" => dates["modified"],
        "sitemap_url" => sitemap_enabled? ? absolute_url("sitemap.xml") : nil
      }
      metadata["json_ld"] = json_ld_for(item, metadata, schema_type, publisher)
      metadata
    end

    # The tags for the head, from metadata_for.
    def head_html(metadata)
      h = ->(value) { CGI.escapeHTML(value.to_s) }
      tags = []
      tags << %(<meta name="description" content="#{h[metadata['description']]}">) if metadata["description"]
      tags << %(<meta name="author" content="#{h[metadata.dig('author', 'name')]}">) if metadata.dig("author", "name")
      tags << %(<meta name="robots" content="#{h[metadata['robots']]}">) if metadata["robots"]
      tags << %(<link rel="canonical" href="#{h[metadata['canonical_url']]}">) if metadata["canonical_url"]
      tags << %(<link rel="sitemap" type="application/xml" href="#{h[metadata['sitemap_url']]}">) if metadata["sitemap_url"]
      tags << %(<meta property="og:site_name" content="#{h[site_title]}">)
      tags << %(<meta property="og:title" content="#{h[metadata['share_title'] || metadata['page_title']]}">)
      share_description = metadata["share_description"] || metadata["description"]
      tags << %(<meta property="og:description" content="#{h[share_description]}">) if share_description
      tags << %(<meta property="og:url" content="#{h[metadata['canonical_url']]}">) if metadata["canonical_url"]
      tags << %(<meta property="og:type" content="#{h[metadata['og_type']]}">)
      tags << %(<meta property="og:locale" content="#{h[metadata['locale']]}">)
      metadata["alternates"].each do |alternate|
        tags << %(<meta property="og:locale:alternate" content="#{h[alternate['locale']]}">)
        tags << %(<link rel="alternate" hreflang="#{h[alternate['hreflang']]}" href="#{h[alternate['url']]}">)
      end
      if (image = metadata["image"])
        tags << %(<meta property="og:image" content="#{h[image['url']]}">)
        tags << %(<meta property="og:image:secure_url" content="#{h[image['url']]}">) if image["url"].start_with?("https://")
        tags << %(<meta property="og:image:alt" content="#{h[image['alt']]}">) if image["alt"]
        tags << %(<meta property="og:image:width" content="#{image['width']}">) if image["width"]
        tags << %(<meta property="og:image:height" content="#{image['height']}">) if image["height"]
      end
      if metadata["og_type"] == "article"
        tags << %(<meta property="article:published_time" content="#{h[metadata['date_published']]}">) if metadata["date_published"]
        tags << %(<meta property="article:modified_time" content="#{h[metadata['date_modified']]}">) if metadata["date_modified"]
        tags << %(<meta property="article:author" content="#{h[metadata.dig('author', 'url')]}">) if metadata.dig("author", "url")
        tags << %(<meta property="article:publisher" content="#{h[metadata.dig('facebook', 'publisher')]}">) if metadata.dig("facebook", "publisher")
      end
      tags << %(<meta property="fb:app_id" content="#{h[metadata.dig('facebook', 'app_id')]}">) if metadata.dig("facebook", "app_id")
      tags << %(<meta property="fb:admins" content="#{h[metadata.dig('facebook', 'admins')]}">) if metadata.dig("facebook", "admins")
      twitter = metadata["twitter"]
      tags << %(<meta name="twitter:card" content="#{h[twitter['card']]}">)
      tags << %(<meta name="twitter:title" content="#{h[metadata['share_title'] || metadata['page_title']]}">)
      tags << %(<meta name="twitter:description" content="#{h[share_description]}">) if share_description
      tags << %(<meta name="twitter:image" content="#{h[image['url']]}">) if image
      tags << %(<meta name="twitter:image:alt" content="#{h[image['alt']]}">) if image && image["alt"]
      tags << %(<meta name="twitter:site" content="#{h[twitter['site']]}">) if twitter["site"]
      tags << %(<meta name="twitter:creator" content="#{h[twitter['creator']]}">) if twitter["creator"]
      metadata["verifications"].each { |item| tags << %(<meta name="#{item['name']}" content="#{h[item['content']]}">) }
      tags << %(<script type="application/ld+json">#{metadata['json_ld']}</script>) if metadata["json_ld"]
      tags.map { |tag| "  #{tag}" }.join("\n")
    end

    # Warnings for pages without a title or description, and for titles and
    # descriptions that repeat, as the theme gives them.
    def warn_about(entries)
      warn "rdocpress: set an absolute url to write canonical URLs, JSON-LD, sitemap.xml and robots.txt" unless absolute?(absolute_url(""))
      entries = entries.select { |_item, metadata| metadata }
      warn_for("Missing SEO title", entries.select { |_item, metadata| metadata["page_title"].to_s.empty? })
      warn_for("Missing SEO description", entries.select { |_item, metadata| metadata["description"].to_s.empty? })
      %w[title description].each do |key|
        entries.group_by { |_item, metadata| metadata[key] }.each do |value, matches|
          next if value.to_s.empty? || matches.length < 2

          warn "rdocpress: Duplicate SEO #{key} '#{value}': #{matches.first(5).map { |item, _| item.source || item.url }.join(', ')}"
        end
      end
    end

    # sitemap.xml's content, from [item, metadata] pairs; nil when the site has
    # none.
    def sitemap_xml(entries)
      return nil unless enabled? && sitemap_enabled? && absolute?(absolute_url(""))

      rows = entries.filter_map do |item, metadata|
        next unless sitemap_candidate?(item, metadata)

        [metadata["canonical_url"], metadata["date_modified"] || xml_time(item.modified)]
      end
      rows.uniq!(&:first)
      rows.sort_by!(&:first)
      body = rows.map do |url, modified|
        lastmod = modified ? "\n    <lastmod>#{xml_escape(modified)}</lastmod>" : ""
        "  <url>\n    <loc>#{xml_escape(url)}</loc>#{lastmod}\n  </url>"
      end.join("\n")
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        #{body}
        </urlset>
      XML
    end

    # robots.txt's content; nil when the site has none. +copy_page+ keeps
    # crawlers off the pages' Markdown copies.
    def robots_txt(copy_page:)
      return nil unless enabled? && settings.fetch("robots_txt", true) != false

      index = settings.fetch("index", true) != false
      lines = ["User-agent: *", index ? "Allow: /" : "Disallow: /"]
      lines << "Disallow: /*.md$" if index && copy_page
      rules = settings["robots_txt_rules"].to_s.strip
      lines.push("", rules) unless rules.empty?
      sitemap = absolute_url("sitemap.xml")
      lines.push("", "Sitemap: #{sitemap}") if sitemap_enabled? && absolute?(sitemap)
      "#{lines.join("\n")}\n"
    end

    # The site's own 404 page, which a page gets with permalink: /404.html.
    def not_found?(url)
      ["404.html", "404/"].include?(url.to_s.delete_prefix("/"))
    end

    def sitemap_candidate?(item, metadata)
      return false unless metadata.is_a?(Hash)
      return false if item.data["sitemap"] == false || not_found?(item.url)

      robots = metadata["robots"].to_s.downcase.split(",").map(&:strip)
      return false if robots.intersect?(%w[noindex none])

      canonical = metadata["canonical_url"]
      absolute?(canonical) && canonical == absolute_url(item.url)
    end

    # The docs root's address plus +path+ (a page's address from the docs
    # root), or +path+ itself when it is a full URL; nil without a url.
    def absolute_url(path)
      return nil if path.nil? || path == false

      string = path.to_s.strip
      return string if absolute?(string)

      root = @site.root_url
      return nil unless root

      "#{root}#{string.delete_prefix('/')}".sub(%r{/index\.html\z}, "/")
    end

    def site_title
      clean_text(@config["title"] || @config.dig("branding", "site_title")) || @site.title
    end

    private

    def exact_title_for(page_config, page_title)
      value = page_config["full_title"]
      return page_title if value == true
      return nil unless value.is_a?(String)

      clean_text(value)
    end

    def full_title_for(page_title, title)
      return title if page_title.to_s.empty?
      return page_title if title.to_s.empty? || page_title == title

      template = settings["title_template"].to_s
      if template.include?(":page") || template.include?(":site")
        clean_text(template.gsub(":page", page_title).gsub(":site", title))
      else
        "#{page_title}#{settings.fetch('title_separator', ' | ')}#{title}"
      end
    end

    def robots_for(item, page_config)
      explicit = page_config["robots"] || item.data["robots"]
      return clean_text(explicit) if explicit && explicit != true
      return "noindex,follow" if !@site.stable? && settings["index_versions"] != true

      noindex = page_config["noindex"] == true || item.data["noindex"] == true || settings.fetch("index", true) == false
      nofollow = page_config["nofollow"] == true || item.data["nofollow"] == true
      return "noindex,#{nofollow ? 'nofollow' : 'follow'}" if noindex

      clean_text(settings["robots"]) || DEFAULT_ROBOTS
    end

    # Link previews show no SVG, so the first image that isn't one wins: the
    # page's, seo.image, the site's logo, then the publisher's.
    def image_for(item, page_config)
      candidates = [page_config["image"] || item.data["image"], settings["image"], @config["logo"],
                    settings.dig("publisher", "logo")]
      candidates.each do |raw|
        next if raw.nil? || raw == false

        image = raw.is_a?(Hash) ? raw : { "path" => raw }
        path = image["path"] || image["src"] || image["url"]
        next if path.to_s.strip.empty?

        if path.to_s.split(/[?#]/).first.to_s.downcase.end_with?(".svg")
          warn_once(path, "rdocpress: skipping SVG social image #{path}: link previews don't show SVG. Set seo.image to a 1200x630 PNG.")
          next
        end

        return {
          "url" => absolute_url(path),
          "alt" => clean_text(image["alt"] || item.data["image_alt"] || item.title || site_title),
          "width" => positive_integer(image["width"]),
          "height" => positive_integer(image["height"])
        }.compact
      end
      nil
    end

    def author_for(item, page_config)
      value = page_config["author"] || item.data["author"] || @config["author"]
      return nil if value.nil? || value == false

      author = value.is_a?(Hash) ? value : { "name" => value }
      name = clean_text(author["name"])
      return nil unless name

      { "name" => name, "url" => absolute_url(author["url"]), "twitter" => clean_text(author["twitter"]) }.compact
    end

    def publisher
      return @publisher if defined?(@publisher)

      raw = settings["publisher"]
      @publisher =
        if raw.is_a?(Hash) && (name = clean_text(raw["name"] || site_title))
          image = raw["logo"] || @config["logo"]
          {
            "type" => %w[Organization Person].include?(raw["type"]) ? raw["type"] : "Organization",
            "name" => name,
            "url" => absolute_url(raw["url"] || ""),
            "logo" => absolute_url(image.is_a?(Hash) ? image["path"] || image["src"] : image),
            "same_as" => Array(raw["same_as"] || raw["sameAs"]).filter_map { |url| absolute_url(url) }
          }.compact
        end
    end

    def twitter_for(item, author)
      site_twitter = hash_value(@config["twitter"])
      page_twitter = hash_value(item.data["twitter"])
      creator = page_twitter["creator"] || page_twitter["username"] || author&.dig("twitter")
      {
        "card" => page_twitter["card"] || site_twitter["card"] || "summary_large_image",
        "site" => twitter_handle(site_twitter["username"]),
        "creator" => twitter_handle(creator)
      }.compact
    end

    def verifications
      values = hash_value(@config["webmaster_verifications"]).dup
      values["google"] ||= @config["google_site_verification"]
      VERIFICATION_NAMES.filter_map do |key, name|
        content = clean_text(values[key])
        { "name" => name, "content" => content } if content
      end
    end

    def alternates_for(item, page_config)
      Array(page_config["alternates"] || item.data["alternates"]).filter_map do |alternate|
        next unless alternate.is_a?(Hash)

        language = clean_text(alternate["lang"] || alternate["hreflang"])
        url = absolute_url(alternate["url"] || alternate["href"])
        next if language.nil? || url.nil?

        { "hreflang" => language, "url" => url, "locale" => language.tr("-", "_") }
      end
    end

    def dates_for(item, page_config)
      theme = hash_value(item.data["jekyll_vitepress"])
      published = page_config["date_published"] || item.data["date_published"]
      modified = page_config["date_modified"] || item.data["date_modified"] || item.data["last_modified_at"] ||
                 theme["last_updated_at"] || item.data["last_updated_at"]
      { "published" => xml_time(published), "modified" => xml_time(modified) }.compact
    end

    def schema_type_for(item, page_config)
      value = page_config["type"] || settings["page_type"]
      value = "WebPage" if value.to_s.empty? || item.home
      clean_text(value)
    end

    def json_ld_for(item, metadata, schema_type, publisher)
      return nil if settings.dig("schema", "enabled") == false
      return nil if metadata["canonical_url"].to_s.empty?

      root_url = absolute_url("")
      website_id = "#{root_url}#website"
      webpage_id = "#{metadata['canonical_url']}#webpage"
      graph = []
      if publisher
        identity = { "@type" => publisher["type"], "@id" => "#{root_url}#identity",
                     "name" => publisher["name"], "url" => publisher["url"] }
        identity["logo"] = { "@type" => "ImageObject", "url" => publisher["logo"] } if publisher["logo"]
        identity["sameAs"] = publisher["same_as"] unless publisher["same_as"].empty?
        graph << identity
      end
      website = { "@type" => "WebSite", "@id" => website_id, "url" => root_url, "name" => site_title,
                  "description" => clean_text(@config["description"]), "inLanguage" => metadata["language"] }.compact
      website["publisher"] = { "@id" => "#{root_url}#identity" } if publisher
      graph << website
      if (image = metadata["image"])
        graph << { "@type" => "ImageObject", "@id" => "#{image['url']}#primaryimage", "url" => image["url"],
                   "contentUrl" => image["url"], "caption" => image["alt"], "width" => image["width"],
                   "height" => image["height"] }.compact
      end
      article = ARTICLE_TYPES.include?(schema_type)
      webpage = { "@type" => article ? "WebPage" : schema_type, "@id" => webpage_id,
                  "url" => metadata["canonical_url"], "name" => metadata["page_title"],
                  "description" => metadata["description"], "isPartOf" => { "@id" => website_id },
                  "inLanguage" => metadata["language"], "datePublished" => metadata["date_published"],
                  "dateModified" => metadata["date_modified"] }.compact
      webpage["primaryImageOfPage"] = { "@id" => "#{image['url']}#primaryimage" } if image
      if (breadcrumbs = breadcrumb_graph(item, metadata["canonical_url"], root_url))
        webpage["breadcrumb"] = { "@id" => "#{metadata['canonical_url']}#breadcrumb" }
        graph << breadcrumbs
      end
      if (software = software_node(item, metadata, root_url))
        webpage["about"] = { "@id" => software["@id"] }
        graph << software
      end
      graph << webpage
      if article
        article_id = "#{metadata['canonical_url']}#article"
        webpage["mainEntity"] = { "@id" => article_id }
        node = { "@type" => schema_type, "@id" => article_id, "mainEntityOfPage" => { "@id" => webpage_id },
                 "isPartOf" => { "@id" => website_id }, "headline" => metadata["page_title"],
                 "description" => metadata["description"], "inLanguage" => metadata["language"],
                 "datePublished" => metadata["date_published"], "dateModified" => metadata["date_modified"] }.compact
        node["image"] = { "@id" => "#{image['url']}#primaryimage" } if image
        node["author"] = person_reference(metadata["author"]) if metadata["author"]
        node["publisher"] = { "@id" => "#{root_url}#identity" } if publisher
        graph << node
      end
      safe_json("@context" => "https://schema.org", "@graph" => graph)
    end

    def breadcrumb_graph(item, canonical, root_url)
      return nil if item.home

      entries = [{ "name" => site_title, "item" => root_url }]
      Array(item.ancestors).each { |title, url| entries << { "name" => clean_text(title), "item" => absolute_url(url) } }
      entries << { "name" => clean_text(item.title || site_title), "item" => canonical }
      entries.reject! { |entry| entry["name"].to_s.empty? || entry["item"].to_s.empty? }
      return nil if entries.length < 2

      { "@type" => "BreadcrumbList", "@id" => "#{canonical}#breadcrumb",
        "itemListElement" => entries.each_with_index.map do |entry, index|
          { "@type" => "ListItem", "position" => index + 1, "name" => entry["name"], "item" => entry["item"] }
        end }
    end

    # SoftwareSourceCode (or SoftwareApplication) about the project, from
    # seo.software, on the home page; a page's own seo.software adds or
    # changes it there, and seo.software: false leaves it out.
    def software_node(item, metadata, root_url)
      page_value = page_config(item)["software"]
      return nil if page_value == false

      site_value = settings["software"]
      return nil unless site_value.is_a?(Hash) || page_value.is_a?(Hash)
      return nil unless page_value.is_a?(Hash) || item.home

      software = hash_value(site_value).merge(hash_value(page_value))
      return nil if software["enabled"] == false

      node = { "@type" => software["type"] || "SoftwareSourceCode", "@id" => "#{root_url}#software",
               "name" => clean_text(software["name"]) || site_title,
               "description" => clean_text(software["description"]) || metadata["description"],
               "url" => absolute_url(software["url"]) || root_url }
      SOFTWARE_FIELDS.each do |key, property|
        value = software[key]
        value = value.join(", ") if value.is_a?(Array) && key == "keywords"
        node[property] = value unless value.nil? || value.to_s.strip.empty?
      end
      node["author"] = person_reference(metadata["author"]) if metadata["author"]
      node["sameAs"] = Array(software["same_as"]) if software["same_as"]
      download = absolute_url(software["download_url"])
      node["downloadUrl"] = download if download
      screenshots = Array(software["screenshot"] || software["screenshots"]).filter_map { |url| absolute_url(url) }
      node["screenshot"] = screenshots.one? ? screenshots.first : screenshots unless screenshots.empty?
      features = Array(software["features"] || software["feature_list"]).map(&:to_s).reject(&:empty?)
      node["featureList"] = features unless features.empty?
      node["isAccessibleForFree"] = true if software["free"] == true
      price = software.fetch("price", software["free"] == true ? 0 : nil)
      node["offers"] = { "@type" => "Offer", "price" => price, "priceCurrency" => software["currency"] || "USD" } unless price.nil?
      node.compact
    end

    def sitemap_enabled?
      settings.fetch("index", true) != false && settings.fetch("sitemap", true) != false
    end

    def canonical_url(value)
      url = absolute_url(value)
      return nil unless url

      uri = URI.parse(url)
      uri.fragment = nil
      uri.to_s
    rescue URI::InvalidURIError
      nil
    end

    def warn_for(label, entries)
      return if entries.empty?

      paths = entries.first(5).map { |item, _| item.source || item.url }.join(", ")
      suffix = entries.length > 5 ? " (and #{entries.length - 5} more)" : ""
      warn "rdocpress: #{label}: #{paths}#{suffix}"
    end

    def warn_once(key, message)
      return if @warned[key]

      @warned[key] = true
      warn message
    end

    def absolute?(value)
      uri = URI.parse(value.to_s)
      uri.is_a?(URI::HTTP) && !uri.host.nil?
    rescue URI::InvalidURIError
      false
    end

    def clean_text(value)
      return nil if value.nil? || value == false

      text = value.to_s.gsub(/\[([^\]]+)\]\([^)]+\)/, '\\1').gsub(/<[^>]*>/, " ").gsub(/[`*~]/, "")
                  .gsub(/\s+/, " ").strip
      text = CGI.unescapeHTML(text)
      text.empty? ? nil : text
    end

    def positive_integer(value)
      integer = Integer(value, exception: false)
      integer if integer&.positive?
    end

    def twitter_handle(value)
      handle = clean_text(value)
      handle ? "@#{handle.delete_prefix('@')}" : nil
    end

    def hash_value(value)
      value.is_a?(Hash) ? value : {}
    end

    def person_reference(author)
      value = { "@type" => "Person", "name" => author["name"] }
      value["url"] = author["url"] if author["url"]
      value
    end

    def xml_time(value)
      return nil if value.nil? || value == false
      return value if value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      time = value.respond_to?(:to_time) ? value.to_time : Time.parse(value.to_s)
      time.xmlschema
    rescue ArgumentError, TypeError
      nil
    end

    def safe_json(value)
      JSON.generate(value).gsub("<", '\\u003c').gsub(">", '\\u003e').gsub("&", '\\u0026')
    end

    def xml_escape(value)
      CGI.escapeHTML(value.to_s)
    end
  end
end
