# frozen_string_literal: true

require "test_helper"
require "json"

class PathsTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    urls:
      pages: ":name/"
      api: "api/:path"
    redirects:
      old/guide: docs/guide.md
      api/: Sample
  YAML

  def output = RdocpressTest.sample_docs_with(SETTINGS)
  def read(path) = File.read(File.join(output, path))
  def doc(path) = Nokogiri::HTML5(read(path))

  def test_relative_links_show_folders
    assert_equal "../", Rdocpress::Paths.relative("chat/index.html", "index.html")
    assert_equal "../tools/", Rdocpress::Paths.relative("chat/index.html", "tools/index.html")
    assert_equal "./", Rdocpress::Paths.relative("index.html", "index.html")
    assert_equal "../api/A/B.html#method-i-x", Rdocpress::Paths.relative("chat/index.html", "api/A/B.html#method-i-x")
    assert_equal "chat.md", Rdocpress::Paths.markdown("chat/index.html")
  end

  def test_pages_are_written_at_their_new_addresses
    %w[index.html index.md guide/index.html guide.md api/Sample.html api/Sample/Chat.html api/Sample/Chat.md].each do |path|
      assert File.exist?(File.join(output, path)), "#{path} is missing"
    end
    refute File.exist?(File.join(output, "docs/guide_md.html"))
    refute File.exist?(File.join(output, "Sample/Chat.html"))
  end

  def test_a_markdown_page_s_copy_is_its_source
    assert_equal File.read(File.join(RdocpressTest::FIXTURE, "docs/guide.md")), read("guide.md")
  end

  def test_links_in_pages_follow_them
    guide = doc("guide/index.html")
    assert_equal "../", guide.at_css("meta[name=rdocpress-root]")["content"]
    assert_equal "guide/", guide.at_css("#vp-page-state")["data-url"]
    assert guide.at_css(%(#vp-sidebar a[href="../api/Sample/Chat.html"])), "sidebar link to the API"
    assert guide.at_css(%(.vp-doc a[href="../"])), "the written link to the introduction"
    assert guide.css("a.rp-code-link").any? { |a| a["href"].start_with?("../api/Sample/Chat.html") }, "code links"
    guide.css("link[rel=stylesheet][href^='../assets/']").each do |link|
      assert File.exist?(File.join(output, "guide", link["href"])), "#{link['href']} is missing"
    end
    assert doc("api/Sample/Chat.html").at_css(%(#vp-sidebar a[href="../../guide/"]))
    assert_equal "../guide.md", guide.at_css(".copy-md-dropdown-item[data-action=view-markdown]")["data-url"]
  end

  def test_search_index_and_llms_txt_use_them
    items = JSON.parse(read("search_index.js")[/= (.*);\s*\z/m, 1])
    assert_equal "guide/", items.find { |item| item["title"] == "Guide" }["url"]
    assert_equal "api/Sample/Chat.html#method-i-with_tool",
                 items.find { |item| item["title"] == "Sample::Chat#with_tool" }["url"]
    assert_includes read("llms.txt"), "- [Guide](guide/)"
  end

  def test_redirects_send_old_addresses_on
    assert_includes read("old/guide/index.html"), %(url=../../guide/")
    assert_includes read("old/guide.html"), %(url=../guide/")
    assert_includes read("api/index.html"), %(url=Sample.html")
  end

  def test_links_above_the_root_keep_pointing_there_from_a_moved_page
    paths = Rdocpress::Paths.new({ "docs/a/chat_md.html" => "chat/index.html" }, folders: true)
    html = %(<html><head></head><body><a href="../../../">stable</a><a href="../../../v1/chat/">v1</a></body></html>)
    links = Nokogiri::HTML5(paths.relink_html(html, from_source: "docs/a/chat_md.html", from_output: "chat/index.html"))
                    .css("a").map { |a| a["href"] }
    assert_equal ["../../", "../../v1/chat/"], links
  end
end
