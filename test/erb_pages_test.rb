# frozen_string_literal: true

require "test_helper"

class ErbPagesTest < Minitest::Test
  SETTINGS = <<~YAML
    title: Sample
    data_dir: extra/data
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
    assert_includes page.at_css("main").text, "Led by our Maintainer, for Sample."
  end

  def test_it_keeps_its_other_settings
    page = Nokogiri::HTML5(read("sponsors/index.html"))
    assert_equal "Who keeps Sample going.", page.at_css("meta[name=description]")["content"]
  end

  def test_its_markdown_copy_is_the_rendered_markdown
    markdown = read("sponsors.md")
    assert_includes markdown, "- [Ada &amp; Co](https://ada.example.com)"
    refute_includes markdown, "<%"
  end
end
