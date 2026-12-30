# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../test__helper'

# Indexed range terms with parameters that hold several values.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedRangeParams < Factbase::Test
  def test_agrees_with_the_plain_factbase_on_many_values
    plain = Factbase.new
    indexed = Factbase::IndexedFactbase.new(Factbase.new)
    scores = [3, 5, 9]
    [plain, indexed].each { |fb| scores.each { |v| fb.insert.score = v } }
    all = [[10, 4], [4, 10], [5, 5], [1, 2], [20, 30]]
    ops = %w[gt gte lt lte]
    ops.each do |op|
      all.each do |limits|
        q = "(#{op} score $limits)"
        params = { 'limits' => limits }
        assert_equal(
          plain.query(q).each(plain, params).map(&:score),
          indexed.query(q).each(indexed, params).map(&:score),
          "#{q} with #{limits}"
        )
      end
    end
  end

  def test_range_keeps_parameter_errors
    plain = Factbase.new([{ 'score' => [1] }])
    indexed = Factbase::IndexedFactbase.new(plain)
    {
      'gt' => [2, Rational(5, 2)],
      'gte' => [2, Rational(5, 2)],
      'lt' => [0, Rational(-1, 2)],
      'lte' => [0, Rational(-1, 2)]
    }.each do |op, limits|
      query = "(#{op} score $limits)"
      assert_empty(indexed.query(query).each(indexed, limits: [limits.first]).to_a)
      [plain, indexed].each do |fb|
        assert_includes(
          assert_raises(Factbase::Term::Wrapped, query) { fb.query(query).each(fb, limits: limits).to_a }.message,
          'Wrong type Rational'
        )
      end
    end
  end

  def test_keeps_range_bounds_lazy
    fb = Factbase::IndexedFactbase.new(Factbase.new([{ 'score' => [1] }]))
    assert_empty(fb.query('(gt score $limits)').each(fb, limits: (2..)).to_a)
    assert_empty(fb.query('(lt score $limits)').each(fb, limits: (..0)).to_a)
  end

  def test_unused_range_is_not_evaluated
    fb = Factbase::IndexedFactbase.new(Factbase.new([{ 'score' => [1] }]))
    assert_equal([1], fb.query('(or (always) (gt score $limits))').each(fb, limits: [2, Rational(5, 2)]).map(&:score))
  end

  def test_does_not_read_a_bare_property_as_a_param
    { 'gt' => [5, 100], 'gte' => [10, 100], 'lt' => [15, -100], 'lte' => [10, -100] }.each do |op, (threshold, param)|
      maps = [{ 'score' => [10], 'threshold' => [threshold] }]
      term = Factbase::Syntax.new("(#{op} score threshold)").to_term
      term.redress!(Factbase::IndexedTerm, idx: {})
      assert_equal(
        1, (term.predict(maps, Factbase.new, { 'threshold' => [param] }) || maps).size,
        "(#{op} score threshold) dropped the fact"
      )
    end
  end
end
