# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "rdocpress"
require "minitest/autorun"
require "tmpdir"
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
  def self.sample_docs_with(settings)
    (@sample_docs_with ||= {})[settings] ||= begin
      dir = Dir.mktmpdir("rdocpress-test")
      Minitest.after_run { FileUtils.rm_rf(dir) }
      config = File.join(dir, "rdocpress.yml")
      File.write(config, settings)
      output = File.join(dir, "docs")
      Dir.chdir(FIXTURE) do
        options = RDoc::Options.load_options
        options.parse(["-f", "rdocpress", "-q", "-o", output, "--rdocpress-config", config, "--main", "README.md",
                       "README.md", "docs", "lib", "sig"])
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
