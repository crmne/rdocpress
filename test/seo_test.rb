# frozen_string_literal: true

require "test_helper"
require "json"

class SEOTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    description: Docs for the Sample gem.
    url: https://docs.example.com
    lang: en-US
    twitter: { username: sample }
    urls: { pages: ":name/" }
    seo:
      page_type: TechArticle
      image: { path: images/card.png, alt: Sample, width: 1200, height: 630 }
      publisher: { name: Sample Inc, url: https://example.com, same_as: [https://github.com/example/sample] }
      software: { repository: https://github.com/example/sample, language: Ruby }
    pages:
      docs/guide.md:
        description: How to install and use Sample.
        seo: { share_title: Install Sample }
      README.md:
        noindex: true
      extra/not-found.md:
        permalink: /404.html
  YAML

  def output = RdocpressTest.sample_docs_with(SETTINGS, extra: ["not-found.md"])
  def read(path) = File.read(File.join(output, path))
  def doc(path) = Nokogiri::HTML5(read(path))
  def meta(document, key) = document.at_css(%(meta[property="#{key}"], meta[name="#{key}"]))&.[]("content")

  def test_a_page_gets_titles_descriptions_and_link_previews
    guide = doc("guide/index.html")
    assert_equal "Guide | Sample", guide.at_css("title").text
    assert_equal "How to install and use Sample.", meta(guide, "description")
    assert_equal "https://docs.example.com/guide/", guide.at_css("link[rel=canonical]")["href"]
    assert_equal "Install Sample", meta(guide, "og:title")
    assert_equal "article", meta(guide, "og:type")
    assert_equal "https://docs.example.com/images/card.png", meta(guide, "og:image")
    assert_equal "summary_large_image", meta(guide, "twitter:card")
    assert_equal "@sample", meta(guide, "twitter:site")
    assert_equal "en_US", meta(guide, "og:locale")
  end

  def test_json_ld_describes_the_page_and_its_place
    graph = JSON.parse(doc("guide/index.html").at_css('script[type="application/ld+json"]').text)["@graph"]
    types = graph.map { |node| node["@type"] }
    assert_includes types, "WebSite"
    assert_includes types, "TechArticle"
    assert_includes types, "Organization"
    breadcrumb = graph.find { |node| node["@type"] == "BreadcrumbList" }
    assert_equal %w[Sample Guide], breadcrumb["itemListElement"].map { |item| item["name"] }
  end

  def test_class_pages_are_described_by_their_comment
    chat = doc("Sample/Chat.html")
    assert_equal "Sample::Chat | Sample", chat.at_css("title").text
    assert_match(/\AA conversation/, meta(chat, "description"))
  end

  def test_a_description_from_the_first_paragraph_keeps_inline_code_and_links_in_the_sentence
    output = RdocpressTest.sample_docs_with(SETTINGS, extra: ["inline-code.md"])
    page = Nokogiri::HTML5(File.read(File.join(output, "inline-code/index.html")))
    assert_equal "Run rdocpress build, then open the site.", meta(page, "description")
  end

  def test_a_class_is_described_by_its_first_paragraph_not_the_list_after_it
    output = RdocpressTest.sample_docs_with(SETTINGS, extra: ["steps.rb"])
    steps = Nokogiri::HTML5(File.read(File.join(output, "Steps.html")))
    assert_equal "Runs a plan’s steps in order, then reports which of them failed:", meta(steps, "description")
  end

  def test_noindex_pages_say_so_and_stay_out_of_the_sitemap
    assert_equal "noindex,follow", meta(doc("index.html"), "robots")
    sitemap = read("sitemap.xml")
    assert_includes sitemap, "<loc>https://docs.example.com/guide/</loc>"
    assert_includes sitemap, "<loc>https://docs.example.com/Sample/Chat.html</loc>"
    refute_includes sitemap, "<loc>https://docs.example.com/</loc>"
  end

  def test_robots_txt_lists_the_sitemap_and_keeps_crawlers_off_markdown_copies
    robots = read("robots.txt")
    assert_includes robots, "Allow: /"
    assert_includes robots, "Disallow: /*.md$"
    assert_includes robots, "Sitemap: https://docs.example.com/sitemap.xml"
  end

  def test_the_home_page_describes_the_software
    graph = JSON.parse(doc("index.html").at_css('script[type="application/ld+json"]').text)["@graph"]
    software = graph.find { |node| node["@type"] == "SoftwareSourceCode" }
    assert_equal "https://github.com/example/sample", software["codeRepository"]
  end

  def test_the_404_page_links_from_the_site_root
    page = Nokogiri::HTML5(read("404.html"))
    assert_equal "/", page.at_css("base")["href"]
    refute_includes read("sitemap.xml"), "404"
    refute_includes read("llms.txt"), "404"
    assert_nil Nokogiri::HTML5(read("guide/index.html")).at_css("base")
  end
end
