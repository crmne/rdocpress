# frozen_string_literal: true

require "test_helper"
require "rdocpress/versioned_build"
require "open3"
require "stringio"

# Builds a throwaway Git repository holding the sample fixture: release v1.0.0,
# release v2.0.0, then an unreleased change on top.
class VersionedBuildTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    url: https://docs.example.com
    urls: { pages: ":name/" }
    versions:
      next: true
      keep:
        - major: 1
          redirect_missing: true
      items:
        - { title: "0.x", url: /v0/ }
        - { title: Changelog, url: https://example.com/changelog, external: true }
    pages:
      README.md:
        layout: home
        hero:
          name: Sample
          install: gem install sample
          install_next: bundle add sample --github example/sample
    build:
      files: [README.md, docs, lib]
      after_assemble: echo "$RDOCPRESS_VERSION_ID" > "$RDOCPRESS_SITE/hook.txt"
  YAML

  def self.site
    @site ||= begin
      dir = Dir.mktmpdir("rdocpress-versions")
      Minitest.after_run { FileUtils.rm_rf(dir) }
      repo = File.join(dir, "repo")
      FileUtils.cp_r(RdocpressTest::FIXTURE, repo)
      File.write(File.join(repo, ".rdocpress.yml"), SETTINGS)
      File.write(File.join(repo, ".rdoc_options"), { "main_page" => "README.md" }.to_yaml)
      git = ->(*args) { Open3.capture2e("git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@example.com", *args).last.success? || raise("git #{args.join(' ')}") }
      git.call("init", "-q", "-b", "main")
      File.write(File.join(repo, "docs", "old.md"), "# Old\n\nOnly in 1.x.\n")
      git.call("add", "-A")
      git.call("commit", "-q", "-m", "1.0")
      git.call("tag", "v1.0.0")
      FileUtils.rm(File.join(repo, "docs", "old.md"))
      git.call("commit", "-q", "-am", "2.0")
      git.call("tag", "v2.0.0")
      File.write(File.join(repo, "docs", "new.md"), "# New\n\nUnreleased.\n")
      git.call("add", "-A")
      git.call("commit", "-q", "-m", "next")
      output = File.join(dir, "site")
      Rdocpress::VersionedBuild.new(source: repo, destination: output, out: ENV["RDOCPRESS_TEST_VERBOSE"] ? $stdout : StringIO.new).run
      output
    end
  end

  def read(path) = File.read(File.join(self.class.site, path))
  def doc(path) = Nokogiri::HTML5(read(path))

  def test_versions_are_put_together
    assert File.exist?(File.join(self.class.site, "guide/index.html")), "stable"
    assert File.exist?(File.join(self.class.site, "next/new/index.html")), "next has its new page"
    refute File.exist?(File.join(self.class.site, "new/index.html")), "stable doesn't"
    assert File.exist?(File.join(self.class.site, "v1/old/index.html")), "v1 keeps its page"
  end

  def test_next_says_what_it_is
    page = doc("next/guide/index.html")
    banner = page.at_css("#vp-version-banner")
    assert_includes banner.text, "unreleased Sample from main"
    assert_equal "../../", banner.at_css("a")["href"]
    assert_equal "Guide | Sample Next", page.at_css("title").text
    assert_equal "noindex,follow", page.at_css("meta[name=robots]")["content"]
    assert_equal "https://docs.example.com/next/guide/", page.at_css("link[rel=canonical]")["href"]
    assert_nil doc("guide/index.html").at_css("#vp-version-banner")
  end

  def test_the_version_selector_lists_every_version
    menu = doc("next/guide/index.html").css("#vp-version-menu a")
    assert_equal ["2.0.0 (stable)", "Next (unreleased)", "1.0.0", "0.x", "Changelog"], menu.map(&:text).map(&:strip)
    assert_equal ["../../", "../", "../../v1/", "../../v0/", "https://example.com/changelog"], menu.map { |a| a["href"] }
    assert_equal "v0/", doc("guide/index.html").css("#vp-version-menu a")[3]["href"].delete_prefix("../")
    assert_equal "Next (unreleased)", doc("next/guide/index.html").at_css("#vp-version-button .text span").text
  end

  def test_pages_only_in_an_older_version_redirect_there
    assert_includes read("old/index.html"), %(url=../v1/old/")
  end

  def test_only_the_stable_docs_are_in_the_sitemap
    assert_includes read("sitemap.xml"), "<loc>https://docs.example.com/guide/</loc>"
    refute_includes read("sitemap.xml"), "/next/"
    assert_includes read("robots.txt"), "Sitemap: https://docs.example.com/sitemap.xml"
  end

  def test_build_hooks_run
    assert_equal "stable", read("hook.txt").strip
  end

  def test_next_shows_its_own_install_command
    assert_includes doc("next/index.html").at_css(".VPHeroInstallCommand").text, "--github example/sample"
    assert_includes doc("index.html").at_css(".VPHeroInstallCommand").text, "gem install sample"
  end
end
