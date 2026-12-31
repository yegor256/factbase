# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/syntax'
require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/head'
require_relative '../../test__helper'

# Test for head term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestHead < Factbase::Test
  def test_takes_the_first_ones
    maps = [{ 'foo' => [1] }, { 'foo' => [2] }, { 'foo' => [3] }]
    assert_equal(
      2,
      Factbase::Term.new(:head, [2, Factbase::Term.new(:always, [])]).predict(maps, Factbase.new(maps), {}).size
    )
  end

  def test_stops_evaluating_after_finding_enough_facts
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 'bad'
    assert_equal(1, fb.query('(head 1 (gt foo 0))').each.to_a.size)
  end

  def test_does_not_turn_a_param_into_a_property
    list = Factbase::Syntax.new('(head 1 (eq y $who))').to_term.predict(
      [{ 'y' => ['first'] }], Factbase.new, { 'who' => ['first'] }
    )
    list.each { |m| refute_includes(m.keys, 'who') }
  end

  def test_refuses_a_negative_count
    maps = [{ 'foo' => [1] }]
    t = Factbase::Term.new(:head, [-1, Factbase::Term.new(:always, [])])
    e = assert_raises(ArgumentError) { t.predict(maps, Factbase.new(maps), {}) }
    assert_includes(e.message, "A non-negative count is expected by 'head', but -1 provided", e.message)
  end

  def test_keeps_the_order_of_the_first_ones
    fb = Factbase.new
    fb.insert.x = 3
    fb.insert.x = 1
    fb.insert.x = 2
    assert_equal([1, 2], fb.query('(head 2 (sorted x (always)))').each.map(&:x))
  end

  def test_takes_all_facts_for_a_huge_count
    fb = Factbase.new
    fb.insert.x = 1
    fb.insert.x = 2
    assert_equal(2, fb.query('(head 99999999999999999999 (always))').each.to_a.size)
  end

  def test_malformed_postprocessors_fail_even_without_prediction
    fb = Factbase.new
    fb.insert.id = 1
    {
      '(head -1 (always))' => 'non-negative count',
      '(head 1)' => 'Too few',
      '(sorted 42 (always))' => 'A symbol',
      '(sorted id 42)' => 'A term',
      '(inverted)' => 'Too few',
      '(inverted 42)' => 'A term'
    }.each do |text, reason|
      assert_includes(assert_raises(ArgumentError) { fb.query(text).to_a }.message, reason, text)
      assert_includes(assert_raises(RuntimeError) { fb.query(text).one }.message, reason, text)
      assert_includes(assert_raises(RuntimeError) { fb.query("(and (always) #{text})").to_a }.message, reason, text)
    end
  end

  def test_short_circuiting_leaves_unreached_postprocessors_alone
    fb = Factbase.new
    fb.insert.id = 1
    assert_equal([1], fb.query('(or (always) (head -1 (always)))').map(&:id))
    assert_empty(fb.query('(and (never) (sorted 42 (always)))').to_a)
  end
end
