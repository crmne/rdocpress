# frozen_string_literal: true

require "test_helper"

class AutoTitleTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    pages:
      extra/untitled.md: { title: Untitled }
      docs/guide.md: { title: Guide }
      extra/not-found.md: { title: Lost, auto_title: false }
  YAML

  def page(name)
    Nokogiri::HTML5(File.read(File.join(RdocpressTest.sample_docs_with(SETTINGS, extra: ["untitled.md", "not-found.md"]), name)))
  end

  def test_a_titled_page_without_a_heading_gets_one
    assert_equal ["Untitled"], page("extra/untitled_md.html").css("h1").map(&:text)
  end

  def test_a_page_with_its_own_heading_keeps_only_that
    assert_equal 1, page("docs/guide_md.html").css("h1").length
  end

  def test_auto_title_false_turns_it_off
    assert_equal ["Page not found"], page("extra/not-found_md.html").css("h1").map { |h1| h1.text.strip }
    refute_includes page("extra/not-found_md.html").at_css(".vp-doc-header")&.to_html.to_s, "Lost"
  end
end
