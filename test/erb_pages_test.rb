# frozen_string_literal: true

require "test_helper"

class ErbPagesTest < Minitest::Test
  SETTINGS = <<~YAML
    title: Sample
    data_dir: extra/data
    includes_dir: extra/includes
    models: { default: gpt-test, count: 3, method: post }
    urls:
      pages: ":name/"
    pages:
      extra/sponsors.md:
        erb: true
        description: Who keeps Sample going.
  YAML

  def output = RdocpressTest.sample_docs_with(SETTINGS, extra: ["sponsors.md"])
  def read(path) = File.read(File.join(output, path))

  def test_a_page_is_rendered_from_the_data_files
    page = Nokogiri::HTML5(read("sponsors/index.html"))
    assert_equal "Sponsors", page.at_css("main h1").text.strip
    assert_includes page.at_css("main").text, "Thanks to our 2 sponsors"
    assert_equal ["Ada & Co", "Grace"], page.css("main li a").map(&:text)
    assert_includes page.at_css("main").text, "Led by our Maintainer, for Sample gpt-test."
  end

  def test_keys_win_over_ruby_s_own_methods
    drop = Rdocpress::ErbPages.wrap({ "count" => 3, "method" => "post", "hash" => "h" })
    assert_equal [3, "post", "h"], [drop.count, drop.method, drop.hash]
    assert_nil drop.missing
    assert_equal({ "count" => 3, "method" => "post", "hash" => "h" }, drop.to_h)
  end

  def test_includes_get_their_values
    page = Nokogiri::HTML5(read("sponsors/index.html"))
    assert_equal "Thanks, Ada & Co!", page.at_css("main p.thanks").text
  end

  def test_erb_in_code_is_written_with_a_double_percent
    page = Nokogiri::HTML5(read("sponsors/index.html"))
    assert_includes page.at_css("main pre").text, %(<%= render "sponsors" %>)
  end

  def test_it_keeps_its_other_settings
    page = Nokogiri::HTML5(read("sponsors/index.html"))
    assert_equal "Who keeps Sample going.", page.at_css("meta[name=description]")["content"]
  end

  def test_its_markdown_copy_is_the_rendered_markdown
    markdown = read("sponsors.md")
    assert_includes markdown, "- [Ada &amp; Co](https://ada.example.com)"
    refute_includes markdown, "<% data"
  end
end
