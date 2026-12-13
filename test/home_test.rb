# frozen_string_literal: true

require "test_helper"

class HomeTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    repository: example/sample
    github_star: { count: 12345 }
    version: { value: v1.4.0 }
    pages:
      README.md:
        layout: home
        hero:
          name: Sample
          logo: { light: images/logo.svg, dark: images/logo-dark.svg, size: 96 }
          download:
            linux_command: curl -fsSL https://example.com/install.sh | sh
            macos: https://example.com/Sample-{version}.dmg
            macos_command: brew install sample
            windows: https://example.com/Sample-{version}.exe
        features:
          - { title: Fast, details: Very., link: https://example.com/fast }
          - { title: Local, link: docs/guide.md, target: _self }
  YAML

  def home = Nokogiri::HTML5(File.read(File.join(RdocpressTest.sample_docs_with(SETTINGS), "index.html")))

  # RDoc writes a Markdown link on the main page relative to its source
  # file, but the page itself is written to the site root.
  def test_a_main_page_in_a_folder_links_its_neighbours_from_the_site_root
    Dir.mktmpdir("rdocpress-main") do |dir|
      FileUtils.mkdir_p(File.join(dir, "docs"))
      File.write(File.join(dir, "docs/index.md"),
                 "# Home\n\nRead [the guide](guide.md), [its setup](guide.md#setup) or [again](rdoc-ref:docs/guide.md).\n")
      File.write(File.join(dir, "docs/guide.md"), "# Guide\n\n## Setup\n\nHello.\n")
      output = File.join(dir, "site")
      Dir.chdir(dir) do
        options = RDoc::Options.load_options
        options.parse(["-f", "rdocpress", "-q", "-o", output, "--main", "docs/index.md", "docs"])
        RDoc::RDoc.new.document(options)
      end
      links = Nokogiri::HTML5(File.read(File.join(output, "index.html"))).css(".vp-doc p a").map { |link| link["href"] }
      assert_equal ["docs/guide_md.html", "docs/guide_md.html#setup", "docs/guide_md.html"], links
    end
  end

  def test_the_hero_shows_its_logo_at_its_size
    logo = home.at_css(".hero-logo")
    assert_equal "--vp-hero-logo-size: 96px", logo["style"]
    assert_equal ["images/logo.svg", "images/logo-dark.svg"], logo.css("img").map { |img| img["src"] }
  end

  def test_the_hero_offers_downloads_for_each_system
    tabs = home.css(".VPHeroDownloadTab").map(&:text)
    assert_equal %w[Linux macOS Windows], tabs
    assert_equal "https://example.com/Sample-1.4.0.dmg", home.at_css("[data-os=macos] .VPHeroDownloadButton")["href"]
    assert_includes home.at_css("[data-os=macos] .VPHeroInstallCommand").text, "brew install sample"
    assert home.at_css(".VPHero.has-cta.is-centered")
  end

  def test_feature_links_open_like_the_theme_opens_them
    external, local = home.css("a.VPFeature")
    assert_equal ["https://example.com/fast", "_blank", "noreferrer"], [external["href"], external["target"], external["rel"]]
    assert_equal ["docs/guide_md.html", "_self"], [local["href"], local["target"]]
  end

  def test_the_star_count_is_written_into_the_page
    count = home.at_css(".VPHeroSocial [data-vp-github-star-count]")
    assert_equal "12,345", count.text
    refute count.key?("hidden")
  end

  def test_pages_hold_the_buttons_they_ask_for
    page = Nokogiri::HTML5(File.read(File.join(RdocpressTest.sample_docs_with(SETTINGS, extra: ["buttons.md"]), "extra/buttons_md.html")))
    assert_equal "https://github.com/other/repo", page.at_css(".vp-doc a.VPMetricButtonGithub")["href"]
    assert_equal "https://rubygems.org/gems/sample", page.at_css(".vp-doc a.VPMetricButtonDownloads")["href"]
    assert_equal "https://github.com/sponsors/someone", page.at_css(".vp-doc a.VPMetricButtonSponsor")["href"]
    assert_nil page.at_css("[data-rdocpress]")
  end
end
