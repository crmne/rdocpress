# frozen_string_literal: true

require "test_helper"

class SocialCardsTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    url: https://docs.example.test
    seo:
      social_cards:
        home_title: "Docs for\\n==every page=="
        colors: { title: "#B30000" }
    pages:
      extra/untitled.md:
        social_card: false
  YAML

  def setup
    skip "ruby-vips and libvips are not installed" unless Rdocpress::SocialCards.vips_available?
  end

  def output = RdocpressTest.sample_docs_with(SETTINGS, extra: ["untitled.md"])

  def test_each_page_gets_a_card_as_its_preview_image
    guide = File.read(File.join(output, "docs", "guide_md.html"))
    home = File.read(File.join(output, "index.html"))

    assert_includes guide, '<meta property="og:image" content="https://docs.example.test/assets/images/social/docs-guide_md.png">'
    assert_includes home, '<meta property="og:image" content="https://docs.example.test/assets/images/social/index.png">'
    card = Vips::Image.new_from_file(File.join(output, "assets/images/social/docs-guide_md.png"))
    assert_equal [1200, 630], [card.width, card.height]
  end

  def test_api_pages_get_cards_too
    assert Dir[File.join(output, "assets/images/social/*.png")].size > 2
  end

  def test_a_page_can_opt_out
    refute Dir[File.join(output, "assets/images/social/*untitled*")].any?
  end

  def test_cards_are_cached
    output
    assert Dir[File.join(ENV.fetch("RDOCPRESS_CACHE_DIR"), "social-cards", "*.png")].any?
  end
end
