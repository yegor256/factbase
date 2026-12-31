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

  def test_keeps_the_comparable_limit_when_the_parameter_has_no_minimum_or_maximum
    plain = Factbase.new
    indexed = Factbase::IndexedFactbase.new(Factbase.new)
    values = [8, 3, 5, 7]
    [plain, indexed].each { |fb| values.each { |value| fb.insert.score = value } }
    bounds = [[5, 'unknown'], ['unknown', 5]]
    expected = { gt: [8, 7], gte: [8, 5, 7], lt: [3], lte: [3, 5] }
    expected.each do |op, scores|
      query = "(#{op} score $limits)"
      bounds.each do |limits|
        params = { 'limits' => limits }
        assert_equal(scores, plain.query(query).each(plain, params).map(&:score), query)
        assert_equal(scores, indexed.query(query).each(indexed, params).map(&:score), query)
      end
    end
  end

  def test_reuses_a_range_query_after_mixed_limits
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    [6, 2, 4].each { |value| fb.insert.score = value }
    lower = fb.query('(gte score $limits)')
    upper = fb.query('(lte score $limits)')
    mixed = { 'limits' => ['unknown', 4] }
    assert_equal([6], lower.each(fb, { 'limits' => [6] }).map(&:score))
    assert_equal([2], upper.each(fb, { 'limits' => [2] }).map(&:score))
    assert_equal([6, 4], lower.each(fb, mixed).map(&:score))
    assert_equal([2, 4], upper.each(fb, mixed).map(&:score))
    assert_equal([6, 2, 4], upper.each(fb, { 'limits' => [6] }).map(&:score))
    assert_equal([6, 2, 4], lower.each(fb, { 'limits' => [2] }).map(&:score))
  end
end
