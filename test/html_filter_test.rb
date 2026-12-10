# frozen_string_literal: true

require "test_helper"

class HtmlFilterTest < Minitest::Test
  include RdocpressTest

  def filter(html)
    Nokogiri::HTML5.fragment(Rdocpress::HtmlFilter.new(store: store).call(html))
  end

  def test_code_blocks_get_the_rouge_markup_the_theme_styles
    block = filter(%(<pre class="bash">gem install x</pre>)).at_css("div.highlighter-rouge")
    assert_equal "language-bash highlighter-rouge", block["class"]
    assert block.at_css("div.highlight > pre.highlight > code")
    assert block.at_css("span.nb"), "highlighted as shell"
  end

  def test_a_pre_keeps_its_extra_classes_and_data_attributes
    html = %(<pre class="ruby home-code-card" data-title="Anthropic" data-switch="true">puts 1</pre>)
    block = filter(html).at_css("div.highlighter-rouge")
    assert_equal "language-ruby highlighter-rouge home-code-card", block["class"]
    assert_equal "Anthropic", block["data-title"]
    assert_equal "true", block["data-switch"]
  end

  def test_list_items_of_one_paragraph_lose_the_paragraph
    list = filter("<ul><li>\n<p>one</p>\n</li><li><p>two</p><p>more</p></li></ul>")
    assert_equal "one", list.at_css("li").inner_html.strip
    assert_equal 2, list.css("li")[1].css("p").length
  end

  def test_untagged_ruby_is_highlighted_as_ruby
    assert filter("<pre>puts 1</pre>").at_css("div.language-ruby")
    assert filter("<pre>not ruby {{</pre>").at_css("div.language-text")
  end

  def test_fence_titles_become_code_block_titles
    block = filter(%(<pre class="ruby">title="app/chat.rb"\nputs 1</pre>)).at_css("div.highlighter-rouge")
    assert_equal "app/chat.rb", block["data-title"]
    assert_equal "puts 1", block.at_css("code").text
    assert_equal "config.rb", filter(%(<pre class="ruby">[config.rb]\nputs 1</pre>)).at_css("div")["data-title"]
  end

  def test_an_array_on_the_first_line_is_code_not_a_title
    block = filter(%(<pre class="ruby">[1, 2]\nputs 1</pre>)).at_css("div.highlighter-rouge")
    assert_nil block["data-title"]
  end

  def test_github_alerts_become_custom_blocks
    block = filter("<blockquote><p>[!WARNING] Be <strong>careful</strong></p></blockquote>").at_css("div.custom-block")
    assert_equal "warning custom-block", block["class"]
    assert_equal "WARNING", block.at_css(".custom-block-title").text
    assert_equal "Be careful", block.css("p").last.text
  end

  def test_containers_across_paragraphs
    html = "<p>::: details Show more</p><p>One</p><p>Two</p><p>:::</p><p>After</p>"
    fragment = filter(html)
    details = fragment.at_css("details.custom-block")
    assert_equal "Show more", details.at_css("summary").text
    assert_equal %w[One Two], details.css("p").map(&:text)
    assert_equal ["details", "p"], fragment.element_children.map(&:name)
    assert_equal "After", fragment.element_children.last.text
  end

  def test_container_in_one_paragraph
    block = filter("<p>::: tip Short note :::</p>").at_css("div.tip.custom-block")
    assert_equal "Short note", block.css("p").last.text
  end

  def test_headings_lose_rdocs_links
    heading = filter(%(<h2 id="x"><a href="#x">See <a href="Foo.html"><code>Foo</code></a></a></h2>)).at_css("h2")
    assert_empty heading.css("a")
    assert_equal "See Foo", heading.text
  end
end
