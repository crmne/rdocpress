# frozen_string_literal: true

require "test_helper"

# Jekyll VitePress's head and footer settings: favicons, self-hosted fonts,
# a heading font, a page's own stylesheets and scripts, analytics, and footer
# brand links.
class SiteExtrasTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    branding:
      favicon:
        svg: /images/logo.svg
        png: { path: /images/favicon-96.png, sizes: 96x96 }
        apple_touch_icon: /images/apple.png
        manifest: /site.webmanifest
        app_title: Sample
    typography:
      heading_font_family: "'Lora', serif"
      fonts:
        - { family: Lora, src: /fonts/lora.woff2, weight: 400 700, preload: true }
    stylesheets: [css/site.css]
    analytics: { plausible: https://stats.example.test/js/pa.js }
    footer:
      show_on_docs: true
      message: Brought to you by me, maker of
      brands:
        - name: Product
          url: https://product.example.test
          logo: { light: https://product.example.test/logo.svg, dark: https://product.example.test/dark.svg }
          height: 36
        - { name: Local, url: https://local.example.test, logo: /images/local.svg }
      more: { text: and more, url: https://example.test/projects, label: More projects }
      copyright: Star it.
      built_with: true
    pages:
      docs/guide.md:
        stylesheets: [/css/page.css]
        scripts: [/js/page.js]
        turbo: false
  YAML

  def html(path) = File.read(File.join(RdocpressTest.sample_docs_with(SETTINGS), path))
  def doc(path) = Nokogiri::HTML5(html(path))

  def test_icons_fonts_stylesheets_and_analytics
    home = doc("index.html")
    icons = home.css("noscript").map(&:inner_html).join
    assert_includes icons, 'href="images/logo.svg"'
    assert_includes icons, 'href="site.webmanifest"'
    assert_includes icons, 'sizes="96x96"'
    assert_includes html("index.html"), '{"rel":"icon","type":"image/svg+xml","href":"images/logo.svg"}'
    assert_equal "Sample", home.at_css('meta[name="apple-mobile-web-app-title"]')["content"]
    refute_includes html("index.html"), "vitepress-logo-mini.svg"
    assert home.at_css('link[rel="preload"][href="fonts/lora.woff2"]')
    assert home.at_css('link[rel="stylesheet"][href="assets/css/fonts.css"]')
    assert_includes home.at_css("#vp-theme-vars").text, "--vp-font-family-heading: 'Lora', serif;"
    assert home.at_css('script[async][src="https://stats.example.test/js/pa.js"]')
    refute home.at_css('link[href*="page.css"]')
    refute home.at_css('meta[name="turbo-visit-control"]')

    assert_includes html("assets/css/fonts.css"),
                    '@font-face { font-family: "Lora"; src: url("../../fonts/lora.woff2") format("woff2"); font-weight: 400 700;'
  end

  # The icons are written from a script, which the links on a moved page
  # don't reach, so its paths start from the site root.
  def test_icons_on_a_moved_page_resolve_from_the_site_root
    output = RdocpressTest.sample_docs_with(%(title: Sample\nurls: { api: "api/:path" }\n))
    chat = Nokogiri::HTML5(File.read(File.join(output, "api/Sample/Chat.html")))
    script = chat.css("script").map(&:text).find { |text| text.include?("vitepress-logo-mini") }
    assert_equal "../../", chat.at_css('meta[name="rdocpress-root"]')["content"]
    assert_includes script, '"href":"assets/images/theme/vitepress-logo-mini.svg"'
    assert_includes script, 'meta[name="rdocpress-root"]'
    assert_includes chat.css("noscript").map(&:inner_html).join, 'href="../../assets/images/theme/vitepress-logo-mini.svg"'
  end

  def test_a_page_brings_its_own_stylesheets_and_scripts
    guide = doc("docs/guide_md.html")
    assert guide.at_css('link[rel="stylesheet"][href="../css/page.css"]')
    assert guide.at_css('link[rel="stylesheet"][href="../css/site.css"]')
    script = guide.at_css('script[src="../js/page.js"]')
    assert script
    refute script["data-turbo-eval"]
    assert_equal "reload", guide.at_css('meta[name="turbo-visit-control"]')["content"]
  end

  def test_footer_brands
    footer = doc("index.html").at_css("footer.VPFooter")
    assert_equal "Brought to you by me, maker of", footer.at_css("p.message").text
    product = footer.at_css('a.footer-brand-link[href="https://product.example.test"]')
    assert_equal "--footer-brand-logo-height: 36px", product["style"]
    assert_equal "https://product.example.test/dark.svg", product.at_css("img.dark")["src"]
    assert_equal "images/local.svg", footer.at_css('a[href="https://local.example.test"] img')["src"]
    assert_equal "and more", footer.at_css('a[aria-label="More projects"]').text
    assert_equal "https://rdocpress.dev", footer.at_css(".footer-built-with a")["href"]
    assert_equal "Star it. Docs built with RDocPress.", footer.at_css(".footer-built-with").text
  end
end
