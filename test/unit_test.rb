# Fast checks that need no Rails app: ruby test/unit_test.rb
require "minitest/autorun"
require "active_support/all"
require "action_view"
require_relative "../lib/bor/probe"
require_relative "../lib/bor/model"

class ProbeTest < Minitest::Test
  Probe = Bor::Probe

  def test_escaped_text
    parts = Probe.template(1) { |(s)| "<b>#{ERB::Util.html_escape(s)}</b>" }
    assert_equal ["<b>", Bor::Hole.new(0, :html), "</b>"], parts
  end

  def test_one_value_in_two_encodings
    parts = Probe.template(1) { |(s)| "<a href=\"/#{ERB::Util.url_encode(s)}\">#{ERB::Util.html_escape(s)}</a>" }
    assert_equal %i[url html], parts.grep(Bor::Hole).map(&:enc)
  end

  def test_refuses_output_that_changes_with_length
    assert_raises(Bor::Unsupported) { Probe.template(1) { |(s)| s[0, 20] } }
  end

  def test_refuses_output_that_changes_case
    assert_raises(Bor::Unsupported) { Probe.template(1) { |(s)| s.upcase } }
  end

  def test_refuses_numbers_that_get_formatted
    assert_raises(Bor::Unsupported) { Probe.template(1, ints: [true]) { |(n)| n.to_fs(:delimited) } }
  end
end

class LiteralTest < Minitest::Test
  def test_text_cannot_escape_a_blood_literal
    assert_equal '"a\\"b\\\\c$${x}\\n"', Bor.str("a\"b\\c${x}\n")
  end

  def test_blood_keywords
    assert_equal "r#type", Bor.id("type")
    assert_equal "name", Bor.id("name")
  end
end
