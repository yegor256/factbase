# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../test__helper'

# Indexed range terms over a fact that holds several values of one property.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedRangeManyValues < Factbase::Test
  def test_gt_yields_a_multi_valued_fact_once
    _assert_yields('(gt x 1)', 1)
  end

  def test_gte_yields_a_multi_valued_fact_once
    _assert_yields('(gte x 1)', 1)
  end

  def test_lt_yields_a_multi_valued_fact_once_per_fact
    _assert_yields('(lt x 10)', 2)
  end

  def test_lte_yields_a_multi_valued_fact_once_per_fact
    _assert_yields('(lte x 10)', 2)
  end

  def test_and_does_not_multiply_a_multi_valued_fact
    _assert_yields('(and (gt x 1) (lt x 10))', 1)
  end

  def test_reuses_a_warm_range_across_operators
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    [3, 5, 1].each { |v| fb.insert.x = v }
    assert_equal([5], fb.query('(gt x 3)').each.map(&:x))
    assert_empty(
      _range_sorts do
        assert_equal([3, 5], fb.query('(gte x 3)').each.map(&:x))
        assert_equal([1], fb.query('(lt x 3)').each.map(&:x))
        assert_equal([3, 1], fb.query('(lte x 3)').each.map(&:x))
      end
    )
  end

  def test_sorts_only_the_added_values_after_a_warm_query
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    [3, 5, 1].each { |v| fb.insert.x = v }
    assert_equal([3], _range_sorts { assert_equal([5], fb.query('(gt x 3)').each.map(&:x)) })
    [4, 0].each { |v| fb.insert.x = v }
    assert_equal([2], _range_sorts { assert_equal([3, 1, 0], fb.query('(lte x 3)').each.map(&:x)) })
  end

  def test_range_falls_back_until_an_incompatible_scope_shrinks
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    term = fb.to_term('(gt x 1)')
    maps = [{ 'x' => [3] }]
    assert_equal(maps, term.predict(maps, fb, {}))
    maps << { 'x' => ['text'] }
    assert_nil(term.predict(maps, fb, {}))
    maps << { 'x' => [4] }
    assert_nil(term.predict(maps, fb, {}))
    maps.pop(2)
    assert_equal(maps, term.predict(maps, fb, {}))
  end

  private

  # Only the shared index sorts new values. Each operator also sorts its
  # matches back into insertion order, even with a warm index.
  def _range_sorts(&)
    source = Factbase::RangeIndex.instance_method(:merge).source_location.first
    sorts = []
    TracePoint.new(:c_call) do |call|
      next unless call.path == source && call.self.is_a?(Array)
      sorts << call.self.size if %i[sort! sort_by!].include?(call.method_id)
    end.enable(&)
    sorts
  end

  def _assert_yields(query, expected)
    plain = Factbase.new
    idx = {}
    indexed = Factbase::IndexedFactbase.new(Factbase.new, idx)
    [plain, indexed].each do |fb|
      first = fb.insert
      first.x = 5
      first.x = 6
      first.x = 7
      fb.insert.x = 0
    end
    assert_equal(expected, indexed.query(query).each(indexed, {}).count, "Indexed #{query} yields too many facts")
    refute_empty(idx, "Indexed #{query} was declined by the index and the full scan decided it")
    assert_equal(
      plain.query(query).each(plain, {}).count,
      indexed.query(query).each(indexed, {}).count,
      "Indexed #{query} disagrees with the plain factbase"
    )
  end
end
