# frozen_string_literal: true

require "test_helper"

class CodeLinkerTest < Minitest::Test
  include RdocpressTest

  def link(code, context: nil, from_path: "index.html", self_type: nil)
    filter = Rdocpress::HtmlFilter.new(store: store, context: context, from_path: from_path)
    html = filter.call(%(<pre class="ruby">#{CGI.escapeHTML(code)}</pre>))
    Nokogiri::HTML5.fragment(html).css("a.rp-code-link").map { |a| [a.text, a["title"], a["href"]] }
  end

  def titles(...)
    link(...).map { |_, title, _| title }
  end

  def test_links_constant_paths_segment_by_segment
    assert_equal [["Sample", "Sample", "Sample.html"], ["Chat", "Sample::Chat", "Sample/Chat.html"]],
                 link("Sample::Chat")
  end

  def test_links_methods_called_on_a_class
    assert_equal ["Sample", "Sample.chat"], titles("Sample.chat")
  end

  def test_follows_rbs_return_types_through_a_chain
    assert_equal ["Sample", "Sample.chat", "Sample::Chat#with_tool", "Sample", "Sample::Tool", "Sample::Chat#ask"],
                 titles("Sample.chat.with_tool(Sample::Tool).ask('hi')")
  end

  def test_types_local_variables_from_their_assignment
    assert_equal ["Sample", "Sample.chat", "Sample::Chat#ask"], titles("chat = Sample.chat\nchat.ask('hi')")
  end

  def test_new_returns_an_instance
    assert_equal ["Sample", "Sample::Chat", "Sample::Chat.new", "Sample::Chat#model"],
                 titles("Sample::Chat.new(model: 'x').model")
  end

  def test_resolves_constants_from_the_documented_class
    chat = store.find_class_named("Sample::Chat")
    assert_equal [["Tool", "Sample::Tool", "Tool.html"]], link("Tool", context: chat, from_path: "Sample/Chat.html")
  end

  def test_leaves_unknown_names_alone
    assert_empty link("chat.ask('hi')\nUnknown.thing")
  end

  def test_continues_chains_over_lines
    assert_equal ["Sample", "Sample.chat", "Sample::Chat#with_tool", "Sample::Chat#ask"],
                 titles("Sample.chat\n  .with_tool(nil)\n  .ask('hi')")
  end

  def test_a_new_statement_forgets_the_last_type
    assert_equal ["Sample", "Sample.chat"], titles("Sample.chat\nask('hi')")
  end

  def test_links_methods_on_self_in_a_methods_source_but_not_locals
    chat = store.find_class_named("Sample::Chat")
    type = Rdocpress::CodeLinker::Type.new(chat, false)
    filter = Rdocpress::HtmlFilter.new(store: store, context: chat, from_path: "Sample/Chat.html")
    html = filter.source("def go(ask)\n  with_tool(ask)\n  model\nend", self_type: type)
    linked = Nokogiri::HTML5.fragment(html).css("a.rp-code-link").map { |a| a["title"] }
    assert_equal ["Sample::Chat#with_tool", "Sample::Chat#model"], linked
  end

  def test_infers_return_types_from_source_without_a_signature
    sample = store.find_module_named("Sample")
    method = sample.find_method("chat", true)
    method.instance_variable_set(:@type_signature_lines, nil)
    linker = Rdocpress::CodeLinker.new(store: store)
    type = linker.send(:inferred_return_type, method, Rdocpress::CodeLinker::Type.new(sample, true))
    assert_equal "Sample::Chat", type.mod.full_name
    refute type.singleton
  end

  def test_a_variable_named_after_the_documented_class_is_an_instance_of_it
    chat = store.find_class_named("Sample::Chat")
    assert_equal ["Sample::Chat#ask"], titles("chat.ask('hi')", context: chat, from_path: "Sample/Chat.html")
  end

  def test_an_assigned_variable_is_not_taken_for_the_documented_class
    chat = store.find_class_named("Sample::Chat")
    assert_empty titles("chat = make\nchat.ask('hi')", context: chat, from_path: "Sample/Chat.html")
  end
end
