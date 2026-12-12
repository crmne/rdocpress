# frozen_string_literal: true

require "test_helper"

class LlmsAreasTest < Minitest::Test
  include RdocpressTest

  SETTINGS = <<~YAML
    title: Sample
    url: https://docs.example.test
    version: { value: "1.4.0" }
    llms:
      intro: "These docs cover Sample {version}.\\n\\n## Quick Reference"
      markdown_links: true
      areas:
        - { id: guides, title: Guides, description: How to use it., pages: [guide] }
        - { id: api, title: API, description: Every class., collections: [api] }
  YAML

  def file(name) = File.read(File.join(RdocpressTest.sample_docs_with(SETTINGS), name))

  def test_the_index_has_the_intro_the_areas_and_markdown_links
    index = file("llms.txt")
    assert_includes index, "These docs cover Sample 1.4.0.\n\n## Quick Reference"
    assert_includes index, "- [Guides](https://docs.example.test/llms-guides.txt): How to use it."
    assert_includes index, "- [Complete documentation](https://docs.example.test/llms-full.txt): Every page in one file."
    assert_includes index, "[Guide](https://docs.example.test/docs/guide_md.md)"
    refute_includes index, "## Full Documentation"
  end

  def test_each_area_file_holds_its_pages
    guides = file("llms-guides.txt")
    api = file("llms-api.txt")
    assert_match(/\A# Sample: Guides\n\n> How to use it\.\n/, guides)
    assert_includes guides, "# Guide"
    refute_includes guides, "# Sample::Chat"
    assert_includes api, "# Sample::Chat"
    refute_includes api, "# Introduction"
  end
end
