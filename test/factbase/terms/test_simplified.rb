# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/always'
require_relative '../../../lib/factbase/terms/never'
require_relative '../../../lib/factbase/terms/or'
require_relative '../../../lib/factbase/terms/simplified'

require_relative '../../test__helper'

# Test for the 'Simplified' class.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSimplified < Factbase::Test
  def test_simplifying_a_programmatic_query_keeps_both_assignments
    fb = Factbase.new
    fb.insert.qty = 2
    assign = Factbase::As.new(%i[unit qty])
    [assign, Factbase::When.new([Factbase::Always.new([]), assign])].each do |operand|
      original = Factbase::Term.new(:and, [operand, operand])
      assert_equal([2, 2], fb.query(original).first['unit'])
      assert_equal([2, 2], fb.query(original.simplify).first['unit'])
    end
    assert_nil(fb.query('(always)').first['unit'])
  end

  def test_keeps_repeated_conditional_writes
    fb = Factbase.new
    fb.insert.x = 1
    assert_equal(
      [[1, 1]],
      fb.query('(and (when (always) (as y 1)) (when (always) (as y 1)))').each.map { |fact| fact['y'] }
    )
  end

  def test_keeps_writes_inside_nested_conditions
    fb = Factbase.new
    fb.insert.x = 1
    operand = '(when (always) (when (always) (as y 1)))'
    assert_equal([[1, 1]], fb.query("(and #{operand} #{operand})").each.map { |fact| fact['y'] })
  end

  def test_unique_operands_simple
    assert_equal(1, Factbase::Simplified.new([Factbase::Or.new([]), Factbase::Or.new([])]).unique.size)
  end

  def test_unique_operands_complex
    assert_equal(
      3,
      Factbase::Simplified.new(
        [
          Factbase::Or.new([Factbase::And.new([]), Factbase::And.new([])]),
          Factbase::Or.new([Factbase::Or.new([]), Factbase::And.new([])]), Factbase::Or.new([Factbase::Or.new([]), Factbase::Or.new([])])
        ]
      ).unique.size
    )
  end

  def test_keeps_a_repeated_as
    fb = Factbase.new
    fb.insert.x = 1
    assert_equal([[1, 1]], fb.query('(and (as y x) (as y x))').each.map { |f| f['y'] })
  end

  def test_keeps_a_repeated_unique
    fb = Factbase.new
    [1, 2].each do |y|
      f = fb.insert
      f.x = 5
      f.y = y
    end
    assert_equal([1, 2], fb.query('(or (unique x) (eq y 1) (unique x))').each.map(&:y))
  end

  def test_keeps_a_repeated_operand_with_a_nested_unique
    fb = Factbase.new
    [1, 2].each do |y|
      f = fb.insert
      f.x = 5
      f.y = y
    end
    assert_equal([1, 2], fb.query('(or (not (not (unique x))) (eq y 1) (not (not (unique x))))').each.map(&:y))
  end
end
