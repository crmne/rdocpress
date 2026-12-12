# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "rdocpress"
require "minitest/autorun"

# Builds never ask GitHub for star counts.
ENV["RDOCPRESS_OFFLINE"] = "1"
require "tmpdir"
# Social cards are cached outside the fixture.
ENV["RDOCPRESS_CACHE_DIR"] = Dir.mktmpdir("rdocpress-cache")
Minitest.after_run { FileUtils.rm_rf(ENV.fetch("RDOCPRESS_CACHE_DIR")) }
require "nokogiri"

module RdocpressTest
  FIXTURE = File.expand_path("fixtures/sample", __dir__)

  # Runs rdoc with the rdocpress generator on the sample fixture, once, and
  # returns the output directory and RDoc's store.
  def self.sample_docs
    @sample_docs ||= begin
      dir = Dir.mktmpdir("rdocpress-test")
      Minitest.after_run { FileUtils.rm_rf(dir) }
      output = File.join(dir, "docs")
      store = nil
      Dir.chdir(FIXTURE) do
        options = RDoc::Options.load_options
        options.parse(["-f", "rdocpress", "-q", "-o", output, "--main", "README.md", "README.md", "docs", "lib", "sig"])
        rdoc = RDoc::RDoc.new
        rdoc.document(options)
        store = rdoc.store
      end
      [output, store]
    end
  end

  def sample_docs
    RdocpressTest.sample_docs
  end

  # The sample fixture built with +settings+ as its .rdocpress.yml, once per
  # settings; returns the output directory.
  # Builds the fixture with +settings+ and any +extra+ files from
  # fixtures/sample/extra, which other builds leave out.
  def self.sample_docs_with(settings, extra: [])
    (@sample_docs_with ||= {})[[settings, extra]] ||= begin
      dir = Dir.mktmpdir("rdocpress-test")
      Minitest.after_run { FileUtils.rm_rf(dir) }
      config = File.join(dir, "rdocpress.yml")
      File.write(config, settings)
      output = File.join(dir, "docs")
      Dir.chdir(FIXTURE) do
        options = RDoc::Options.load_options
        options.parse(["-f", "rdocpress", "-q", "-o", output, "--rdocpress-config", config, "--main", "README.md",
                       "README.md", "docs", "lib", "sig", *extra.map { |file| "extra/#{file}" }])
        RDoc::RDoc.new.document(options)
      end
      output
    end
  end

  def page(path)
    Nokogiri::HTML5(File.read(File.join(sample_docs.first, path)))
  end

  def store
    sample_docs.last
  end
end
