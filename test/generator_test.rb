# frozen_string_literal: true

require "test_helper"
require "json"

class GeneratorTest < Minitest::Test
  include RdocpressTest

  def test_writes_pages_markdown_assets_and_indexes
    output = sample_docs.first
    %w[index.html index.md docs/guide_md.html docs/guide_md.md Sample.html Sample/Chat.html
       Sample/Chat.md llms.txt search_index.js assets/css/rouge.css assets/js/rdocpress.js assets/vendor/turbo.js].each do |path|
      assert File.exist?(File.join(output, path)), "#{path} is missing"
    end
  end

  def test_pages_share_one_turbo_frame_and_point_at_the_root
    chat = page("Sample/Chat.html")
    assert chat.at_css("turbo-frame#vp-content-frame #vp-page-state[data-url='Sample/Chat.html']")
    assert_equal "../", chat.at_css("meta[name=rdocpress-root]")["content"]
    assert_equal "./", page("index.html").at_css("meta[name=rdocpress-root]")["content"]
    chat.css("head script").each { |script| assert_equal "false", script["data-turbo-eval"] }
  end

  def test_sidebar_lists_guides_and_the_api_tree
    sidebar = page("Sample/Chat.html").at_css("#vp-sidebar")
    groups = sidebar.css("section.level-0 > .item h2").map(&:text)
    assert_equal ["Guide", "API Reference"], groups
    active = sidebar.at_css(".VPSidebarItem.is-active a")
    assert_equal "../Sample/Chat.html", active["href"]
    assert sidebar.at_css(".VPSidebarItem.has-active a[href='../Sample.html']")
  end

  def test_class_page_lists_members_with_anchors
    chat = page("Sample/Chat.html")
    assert_equal "Sample::Chat", chat.at_css("h1").text
    %w[method-c-new method-i-ask method-i-with_tool attribute-i-model].each do |id|
      assert chat.at_css("h3##{id}"), "#{id} is missing"
    end
    assert_match "Sample::Reply", chat.at_css("#method-i-ask ~ .rp-type-signature").text
    source_links = chat.css("#method-i-ask_with ~ details.rp-source a.rp-code-link").map { |a| a["title"] }
    assert_equal ["Sample::Chat#with_tool", "Sample::Chat#ask"], source_links.first(2)
  end

  def test_pager_follows_the_sidebar
    pager = page("docs/guide_md.html").css(".pager-link")
    assert_equal [["../index.html", "Introduction"], ["../Sample.html", "Sample"]],
                 pager.map { |link| [link["href"], link.at_css(".title").text] }
  end

  def test_search_index_lists_pages_classes_and_methods
    js = File.read(File.join(sample_docs.first, "search_index.js"))
    items = JSON.parse(js[/= (.*);\s*\z/m, 1])
    titles = items.map { |item| item["title"] }
    assert_includes titles, "Guide"
    assert_includes titles, "Sample"
    assert_includes titles, "Sample::Chat"
    assert_includes titles, "Sample::Chat#with_tool"
    assert_equal "Sample/Chat.html#method-i-with_tool", items.find { |i| i["title"] == "Sample::Chat#with_tool" }["url"]
  end

  def test_llms_txt_lists_pages_in_sidebar_order
    llms = File.read(File.join(sample_docs.first, "llms.txt"))
    assert_includes llms, "## Overview\n\n- [Introduction](index.html): A sample library."
    assert_includes llms, "## Guide\n\n- [Guide](docs/guide_md.html)"
    assert_includes llms, "- [Sample::Chat](Sample/Chat.html): A conversation"
    assert_includes llms, "- [Complete documentation](llms-full.txt)"
  end

  def test_llms_full_txt_holds_every_page
    full = File.read(File.join(sample_docs.first, "llms-full.txt"))
    assert_includes full, "# Guide\n\nCanonical URL: docs/guide_md.html\n\n## Installing"
    assert_includes full, "# Sample::Chat\n\nCanonical URL: Sample/Chat.html"
  end

  def test_a_written_link_to_the_main_page_reaches_it
    assert page("docs/guide_md.html").at_css(%(.vp-doc a[href="../index.html"])), "link to README.md"
  end

  def test_a_page_is_described_by_its_first_paragraph
    assert_equal "A sample library.", page("index.html").at_css("meta[name=description]")["content"]
  end
end
