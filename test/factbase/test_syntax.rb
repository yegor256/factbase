# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase/syntax'
require_relative '../test__helper'

# Syntax test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSyntax < Factbase::Test
  def test_matches_properties_named_like_delimiter_tokens
    fb = Factbase.new
    f = fb.insert
    f.open = 1
    f.close = 2
    assert_equal(1, fb.query('(and (eq open 1) (eq close 2))').count)
    assert_equal(1, fb.query('(and (exists open) (exists close))').count)
  end

  def test_keeps_parentheses_inside_string_literals
    fb = Factbase.new
    fb.insert.text = '()'
    assert_equal(1, fb.query('(eq text "()")').count)
  end

  def test_parses_string_right
    [
      "(foo 'abc')",
      "(foo 'one two')",
      "(foo 'one two three   ')",
      "(foo 'one two three   ' 'tail tail')"
    ].each do |q|
      assert_equal(q, Factbase::Syntax.new(q).to_term.to_s, q)
    end
  end

  def test_parses_empty_string_literal
    assert_equal("(eq foo '')", Factbase::Syntax.new('(eq foo "")').to_term.to_s)
  end

  def test_matches_empty_string_literal
    fb = Factbase.new
    fb.insert.foo = 'hello'
    assert_equal(0, fb.query('(eq foo "")').each.to_a.size)
  end

  def test_refuses_text_glued_to_a_closing_quote
    [
      "(eq foo 'a'bar)",
      '(eq foo "a"bar)',
      "(eq foo ''bar)",
      '(eq foo ""bar)',
      "(eq foo 'hello'world)",
      '(eq foo "hello"world)'
    ].each do |q|
      assert_includes(
        assert_raises(StandardError) { Factbase::Syntax.new(q).to_term }.message,
        'glued',
        "Query #{q} should reject glued text"
      )
    end
  end

  def test_refuses_adjacent_glued_string_literals
    [
      "(concat 'foo''bar')",
      '(concat "foo""bar")',
      '(concat "foo"\'bar\')',
      '(concat \'foo\'"bar")'
    ].each do |q|
      assert_includes(
        assert_raises(StandardError) { Factbase::Syntax.new(q).to_term }.message,
        'glued',
        "Query #{q} should reject glued string literals"
      )
    end
  end

  def test_refuses_digits_or_symbols_glued_to_string
    [
      "(eq foo 'hello'123)",
      '(eq foo "hello"456)',
      "(eq foo 'hello'_bar)",
      "(eq foo 'hello'$bar)"
    ].each do |q|
      assert_includes(
        assert_raises(StandardError) { Factbase::Syntax.new(q).to_term }.message,
        'glued',
        "Query #{q} should reject glued tokens"
      )
    end
  end

  def test_refuses_glued_text_after_escaped_quote_or_slash
    [
      "(eq foo 'it\\'s'glued)",
      '(eq foo "tail\\\\"glued)'
    ].each do |q|
      assert_includes(
        assert_raises(StandardError) { Factbase::Syntax.new(q).to_term }.message,
        'glued',
        "Query #{q} should reject glued text after escape"
      )
    end
  end

  def test_still_ends_a_literal_at_a_bracket
    assert_equal("(eq foo 'a')", Factbase::Syntax.new("(eq foo 'a')").to_term.to_s)
    assert_equal("(not (eq foo 'a'))", Factbase::Syntax.new("(not (eq foo 'a'))").to_term.to_s)
  end

  def test_accepts_valid_delimiters_after_closing_quote
    [
      "(foo 'a' 'b')",
      "(foo 'a'\t'b')",
      "(foo 'a'\n'b')",
      "(foo 'a'\r\n'b')",
      "(and (eq foo 'a')(eq bar 'b'))"
    ].each do |q|
      assert_instance_of(Factbase::Term, Factbase::Syntax.new(q).to_term)
    end
  end

  def test_queries_with_properly_delimited_strings
    fb = Factbase.new
    fb.insert.foo = 'a'
    assert_equal(1, fb.query("(eq foo 'a')").each.to_a.size)
    assert_equal(0, fb.query("(eq foo 'b')").each.to_a.size)
  end

  def test_makes_abstract_terms
    {
      '(foo $bar)' => true,
      '(foo (bar (a (b c (f $bar)))))' => true,
      '(foo (bar (a (b c (f bar)))))' => false
    }.each do |q, a|
      assert_equal(a, Factbase::Syntax.new(q).to_term.abstract?)
    end
  end

  def test_makes_static_terms
    {
      '(never_defined bar)' => false,
      '(never_defined "bar")' => true,
      '(agg (always) (max id))' => true
    }.each do |q, a|
      assert_equal(a, Factbase::Syntax.new(q).to_term.static?)
    end
  end

  def test_simple_parsing
    [
      '(foo)',
      '(foo (bar) (zz 77)   ) # hey',
      "# hello\n\n\n(foo ($bar))",
      "(eq foo   \n\n 'Hello, world!'\n)\n",
      "(eq x 'Hello, \\' \n) \\' ( world!')",
      "# this is a comment\n(eq foo # test\n 42)\n\n# another comment\n",
      "(foo 'Hello,\n\nworld!\r\t\n')\n",
      "(or ( a 4) (b 5) (always) (and (always) (c 5) \t\t(r 7 w8s w8is 'Foo')))"
    ].each do |q|
      refute_nil(Factbase::Syntax.new(q).to_term)
    end
  end

  def test_tokenizes_across_newline
    assert_equal('(eq foo 1)', Factbase::Syntax.new("(eq foo\n1)").to_term.to_s)
  end

  def test_tokenizes_across_tab
    assert_equal('(eq foo 1)', Factbase::Syntax.new("(eq\tfoo 1)").to_term.to_s)
  end

  def test_exact_parsing
    [
      '(foo)',
      '(foo 7)',
      "(foo 7 'Dude')",
      "(r 'Dude\\'s Friend')",
      "(r 'I\\'m \\\"good\\\"')",
      '(foo x y z)',
      "(foo x y z t f 42 'Hi!# you' 33)",
      '(foo (x) y z)',
      '(eq t 2024-05-25T19:43:48Z)',
      '(eq t 2024-05-25T19:43:48Z)',
      '(eq t 3.1415926)',
      '(eq t 3.0e+21)',
      "(foo (x (f (t (y 42 'Hey you'))) (never) (r 3)) y z)"
    ].each do |q|
      assert_equal(q, Factbase::Syntax.new(q).to_term.to_s, q)
    end
  end

  def test_parses_negative_exponent_float
    assert(Factbase::Syntax.new('(eq t 1.5e-10)').to_term.evaluate({ 't' => 1.5e-10 }, [], Factbase.new))
  end

  def test_parses_float_with_uppercase_exponent
    assert(Factbase::Syntax.new('(eq ratio 1.5E-10)').to_term.evaluate({ 'ratio' => 1.5e-10 }, [], Factbase.new))
  end

  def test_parses_float_with_unsigned_exponent
    assert(Factbase::Syntax.new('(eq ratio 1.2e3)').to_term.evaluate({ 'ratio' => 1200.0 }, [], Factbase.new))
  end

  def test_parses_float_without_a_dot
    assert(Factbase::Syntax.new('(eq t 1e10)').to_term.evaluate({ 't' => 1e10 }, [], Factbase.new))
    assert(Factbase::Syntax.new('(eq t 2e-3)').to_term.evaluate({ 't' => 2e-3 }, [], Factbase.new))
  end

  def test_names_the_term_with_too_few_operands
    %w[size contains gte plus].each do |name|
      fb = Factbase.new
      fb.insert.foo = 42
      error = assert_raises(RuntimeError) { fb.query("(#{name})").each.to_a }
      assert_includes(error.message, "for '#{name}'", error.message)
    end
  end

  def test_parses_boolean_literals
    assert(Factbase::Syntax.new('(eq flag true)').to_term.evaluate({ 'flag' => [true] }, [], Factbase.new))
    assert(Factbase::Syntax.new('(eq flag false)').to_term.evaluate({ 'flag' => [false] }, [], Factbase.new))
  end

  def test_parses_a_time_with_fractional_seconds
    t = Time.parse('2026-09-05T07:00:00.123456Z')
    assert(
      Factbase::Syntax.new("(eq when #{t.utc.iso8601(6)})").to_term.evaluate(
        { 'when' => [t] }, [], Factbase.new
      )
    )
  end

  def test_rejects_an_impossible_date_literal
    assert_raises(Factbase::Syntax::Broken) do
      Factbase::Syntax.new('(eq created 2012-02-30T00:00:00Z)').to_term
    end
  end

  def test_accepts_a_day_the_julian_calendar_skipped
    assert(
      Factbase::Syntax.new('(eq t 1582-10-10T00:00:00Z)').to_term.evaluate(
        { 't' => [Time.utc(1582, 10, 10)] }, [], Factbase.new
      ),
      'the literal of a Gregorian day skipped by the Julian calendar does not match its time'
    )
  end

  def test_finds_a_fact_stored_on_a_day_the_julian_calendar_skipped
    fb = Factbase.new
    fb.insert.t = Time.utc(1582, 10, 14, 23, 59, 59)
    assert_equal(1, fb.query('(eq t 1582-10-14T23:59:59Z)').each.to_a.size, 'a fact on 1582-10-14 is not found')
  end

  def test_rejects_a_leap_day_only_the_julian_calendar_has
    assert_raises(Factbase::Syntax::Broken, 'a Julian leap day is not refused') do
      Factbase::Syntax.new('(eq t 1500-02-29T00:00:00Z)').to_term
    end
  end

  def test_rejects_a_century_leap_day_the_gregorian_calendar_drops
    assert_raises(Factbase::Syntax::Broken, 'a century leap day dropped by Gregorian calendar is not refused') do
      Factbase::Syntax.new('(eq t 1700-02-29T00:00:00Z)').to_term
    end
  end

  def test_accepts_a_leap_day_both_calendars_have
    assert(
      Factbase::Syntax.new('(eq t 1600-02-29T00:00:00Z)').to_term.evaluate(
        { 't' => [Time.utc(1600, 2, 29)] }, [], Factbase.new
      ),
      'the literal of a leap day of both calendars does not match its time'
    )
  end

  def test_prints_a_time_with_fractional_seconds
    assert_equal(
      '(eq t 2024-01-01T00:00:00.500000000Z)',
      Factbase::Syntax.new('(eq t 2024-01-01T00:00:00.5Z)').to_term.to_s
    )
  end

  def test_round_trips_a_time_with_a_negative_year
    fb = Factbase.new
    t = Time.utc(-1, 1, 1)
    fb.insert.when = t
    term = Factbase::Term.new(:eq, [:when, t])
    assert_equal(
      t,
      Factbase::Syntax.new(term.to_s).to_term.operands[1],
      'the negative-year time literal does not parse back into the same time'
    )
    assert_equal(1, fb.query(term.to_s).each.to_a.size, 'a fact with a negative-year time is not found')
  end

  def test_round_trips_a_time_with_a_five_digit_year
    fb = Factbase.new
    t = Time.utc(10_000, 1, 1)
    fb.insert.when = t
    term = Factbase::Term.new(:eq, [:when, t])
    assert_equal(
      t,
      Factbase::Syntax.new(term.to_s).to_term.operands[1],
      'the five-digit-year time literal does not parse back into the same time'
    )
    assert_equal(1, fb.query(term.to_s).each.to_a.size, 'a fact with a five-digit-year time is not found')
  end

  def test_rejects_a_plus_signed_year_literal
    assert_raises(Factbase::Syntax::Broken, 'a plus-signed year literal is not refused') do
      Factbase::Syntax.new('(eq t +10000-01-01T00:00:00Z)').to_term
    end
  end

  def test_parses_time_with_positive_utc_offset
    term = Factbase::Syntax.new('(eq when 2024-01-01T12:00:00+03:00)').to_term
    assert_instance_of(Time, term.operands[1])
    assert_predicate(term.operands[1], :utc?)
    assert_equal(Time.utc(2024, 1, 1, 9, 0, 0), term.operands[1])
    assert_equal('(eq when 2024-01-01T09:00:00Z)', term.to_s)
  end

  def test_parses_time_with_negative_utc_offset
    term = Factbase::Syntax.new('(eq when 2024-01-01T12:00:00-05:00)').to_term
    assert_instance_of(Time, term.operands[1])
    assert_predicate(term.operands[1], :utc?)
    assert_equal(Time.utc(2024, 1, 1, 17, 0, 0), term.operands[1])
    assert_equal('(eq when 2024-01-01T17:00:00Z)', term.to_s)
  end

  def test_parses_time_with_offset_and_fractional_seconds
    term = Factbase::Syntax.new('(eq when 2024-01-01T12:00:00.500+02:00)').to_term
    assert_instance_of(Time, term.operands[1])
    assert_predicate(term.operands[1], :utc?)
    assert_equal(Time.utc(2024, 1, 1, 10, 0, 0, 500_000), term.operands[1])
    assert_equal('(eq when 2024-01-01T10:00:00.500000000Z)', term.to_s)
  end

  def test_matches_facts_using_offset_time_literal
    fb = Factbase.new
    fb.insert.when = Time.utc(2024, 1, 1, 9, 0, 0)
    assert_equal(1, fb.query('(eq when 2024-01-01T12:00:00+03:00)').count)
    assert_equal(1, fb.query('(eq when 2024-01-01T04:00:00-05:00)').count)
  end

  def test_rejects_impossible_time_with_offset
    assert_raises(Factbase::Syntax::Broken) do
      Factbase::Syntax.new('(eq created 2024-02-30T12:00:00+03:00)').to_term
    end
    assert_raises(Factbase::Syntax::Broken) do
      Factbase::Syntax.new('(eq created 2024-01-01T12:00:00+25:00)').to_term
    end
  end

  def test_simple_matching
    m = { 'foo' => ['Hello, world!'], 'bar' => [42], 'z' => [1, 2, 3, 4] }
    {
      '(eq z 1)' => true,
      '(or (eq bar 888) (eq z 1))' => true,
      "(or (gt bar 100) (eq foo 'Hello, world!'))" => true
    }.each do |k, v|
      assert_equal(v, Factbase::Syntax.new(k).to_term.evaluate(m, [], Factbase.new), k)
    end
  end

  def test_explains_empty_and_non_term_queries
    {
      '' => 'No tokens',
      '   ' => 'No tokens',
      '# only a comment' => 'No tokens',
      '()' => 'No token found',
      '(and ())' => 'No token found',
      ')' => 'Closing too soon',
      '42' => 'is not an instance of Term',
      "'hello'" => 'is not an instance of Term',
      'x' => 'is not an instance of Term'
    }.each do |query, message|
      assert_includes(
        assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new(query).to_term }.message,
        message, query.inspect
      )
    end
  end

  def test_broken_syntax
    [
      '',
      '()',
      '(foo',
      '(foo $)',
      '(foo 1) (bar 2)',
      'some text',
      '"hello, world!',
      '(foo 7',
      "(foo 7 'Dude'",
      '(foo x y z (',
      '(bad-term-name 42)',
      '(foo x y (z t (f 42 ',
      ')foo ) y z)',
      ")y 42 'Hey you)",
      ')',
      '"'
    ].each do |q|
      msg = assert_raises(q) do
        Factbase::Syntax.new(q).to_term
      end.message
      assert_includes(msg, q, msg)
    end
  end

  def test_raises_on_broken_syntax
    100.times do
      q = [
        '(', ')', '#test', '$foo', '%what',
        '"hello"', '42', '+', '?', '!', '\"',
        '\'', 'привет'
      ].shuffle.join(' . ')
      assert_raises(Factbase::Syntax::Broken, q) do
        Factbase::Syntax.new(q).to_term
      end
    end
  end

  def test_cannot_parse_term_followed_by_word
    seed = Random.new_seed
    rnd = Random.new(seed)
    q = "(eq x 1) #{Array.new(rnd.rand(1..16)) { [*'a'..'z'].sample(random: rnd) }.join}"
    assert_raises(Factbase::Syntax::Broken, "trailing word in #{q.inspect} was ignored, seed #{seed}") do
      Factbase::Syntax.new(q).to_term
    end
  end

  def test_cannot_parse_term_followed_by_glued_word
    seed = Random.new_seed
    rnd = Random.new(seed)
    q = "(eq x 1)#{Array.new(rnd.rand(1..16)) { rnd.rand(0x430..0x44f).chr(Encoding::UTF_8) }.join}"
    assert_raises(Factbase::Syntax::Broken, "glued word in #{q.inspect} was ignored, seed #{seed}") do
      Factbase::Syntax.new(q).to_term
    end
  end

  def test_cannot_parse_term_followed_by_number
    seed = Random.new_seed
    q = "(eq x 1) #{Random.new(seed).rand(-1_000_000..1_000_000)}"
    assert_raises(Factbase::Syntax::Broken, "trailing number in #{q.inspect} was ignored, seed #{seed}") do
      Factbase::Syntax.new(q).to_term
    end
  end

  def test_cannot_query_with_trailing_word
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    fb.insert.x = 1
    q = "(eq x 1) #{Array.new(rnd.rand(1..16)) { [*'a'..'z'].sample(random: rnd) }.join}"
    assert_raises(Factbase::Syntax::Broken, "query #{q.inspect} ran with its tail ignored, seed #{seed}") do
      fb.query(q).each.to_a
    end
  end

  def test_parses_term_followed_by_comment
    seed = Random.new_seed
    rnd = Random.new(seed)
    q = "(eq x 1) # #{Array.new(rnd.rand(1..16)) { rnd.rand(0x430..0x44f).chr(Encoding::UTF_8) }.join}"
    assert_equal('(eq x 1)', Factbase::Syntax.new(q).to_term.to_s, "comment in #{q.inspect} broke it, seed #{seed}")
  end

  def test_simplification
    {
      '(foo)' => '(foo)',
      '(and (foo) (foo))' => '(and (foo))',
      '(and (foo) (or (and (eq a 1))) (eq a 1) (foo))' => '(and (foo) (or (and (eq a 1))) (eq a 1))'
    }.each do |s, t|
      assert_equal(t, Factbase::Syntax.new(s).to_term.to_s)
    end
  end

  def test_fails_when_term_is_not_a_class
    assert_raises(StandardError) { Factbase::Syntax.new('(foo 1)', term: 'hello') }
  end

  def test_fails_when_term_is_wrong_class
    assert_raises(StandardError) { Factbase::Syntax.new('(bar 1)', term: String).to_term }
  end

  def test_fails_when_term_is_incorrectly_defined_class
    assert_includes(
      assert_raises(StandardError) { Factbase::Syntax.new('(bar 1)', term: FakeTerm).to_term }.message,
      'wrong number of arguments'
    )
  end

  class FakeTerm < Factbase::Term
    def initialize(invalid)
      super
      @x = invalid
    end
  end

  def test_ends_a_comment_at_a_carriage_return
    assert_equal('(eq x 1)', Factbase::Syntax.new("# comment\r(eq x 1)").to_term.to_s)
  end

  def test_keeps_broken_message_short
    [
      "#{'(not ' * 20_000}(always)#{')' * 20_000}",
      "(eq x '#{'a' * 100_000}'",
      '(eq x 1))'
    ].each do |q|
      e = assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new(q).to_term }
      assert_operator(e.message.length, :<, 500, e.message)
      assert_equal(1, e.message.lines.size, e.message)
    end
  end

  def test_refuses_float_literals_out_of_range
    %w[1e9999 1e-9999 -2.5e-9999 1E9999].each do |t|
      assert_includes(
        assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new("(eq x #{t})").to_term }.message,
        'out of range'
      )
    end
    assert_equal('(eq x 0.0)', Factbase::Syntax.new('(eq x 0.0e-9999)').to_term.to_s)
  end

  def test_parses_a_string_that_ends_in_an_escaped_backslash
    assert_equal('tail\\', Factbase::Syntax.new('(eq x "tail\\\\")').to_term.operands[1])
    assert_equal("x'y", Factbase::Syntax.new("(eq x 'x\\'y')").to_term.operands[1])
  end

  def test_reports_extra_closing_parenthesis
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(and (eq a 1)))').to_term }.message,
      'Unexpected closing parenthesis at character 14'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(and (eq a 1))))').to_term }.message,
      'Unexpected closing parenthesis at character 14'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new(')foo').to_term }.message,
      'Unexpected closing parenthesis at character 0'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new(')').to_term }.message,
      'Unexpected closing parenthesis at character 0'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new("# comment\n  (eq a 1))").to_term }.message,
      'Unexpected closing parenthesis at character 20'
    )
  end

  def test_reports_missing_closing_parenthesis
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(and (eq a 1)').to_term }.message,
      'Unclosed parenthesis at character 0'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(and (eq a 1').to_term }.message,
      'Unclosed parenthesis at character 5'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(').to_term }.message,
      'Unclosed parenthesis at character 0'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(foo 7').to_term }.message,
      'Unclosed parenthesis at character 0'
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new("# lead\n  (and   (eq a 1").to_term }.message,
      'Unclosed parenthesis at character 16'
    )
  end

  def test_reports_unexpected_extra_token
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) { Factbase::Syntax.new('(eq a 1) 42').to_term }.message,
      "unexpected token '42' at character 9"
    )
    assert_includes(
      assert_raises(Factbase::Syntax::Broken) do
        Factbase::Syntax.new("# head\n (eq a 1) # tail\n  42").to_term
      end.message,
      "unexpected token '42' at character 26"
    )
  end
end
