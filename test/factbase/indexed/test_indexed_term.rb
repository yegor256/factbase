# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../../lib/factbase/indexed/indexed_term'
require_relative '../../../lib/factbase/taped'
require_relative '../../../lib/factbase/term'

require_relative '../../test__helper'

# Term test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedTerm < Factbase::Test
  def test_a_missed_lookup_does_not_hide_an_invalid_item_in_a_filter
    plain = Factbase.new
    row = plain.insert
    row.repository = 17
    row.issue = 3
    indexed = Factbase::IndexedFactbase.new(plain)
    {
      '(eq issue $ids)' => [4, nil],
      '(and (eq repository 17) (eq issue $ids))' => [4, nil],
      '(or (eq issue $ids) (eq issue 1))' => [4, nil],
      '(not (eq issue $ids))' => [3, nil]
    }.each do |query, ids|
      assert_equal(
        assert_raises(RuntimeError) { plain.query(query).each(plain, ids:).to_a }.message,
        assert_raises(RuntimeError) { indexed.query(query).each(indexed, ids:).to_a }.message,
        query
      )
    end
    assert_empty(indexed.query('(and (eq repository 0) (eq issue $ids))').each(indexed, ids: [4, nil]).to_a)
    assert_equal([3], indexed.query('(eq issue $ids)').each(indexed, ids: [4, 3]).map(&:issue))
  end

  def test_names_the_term_when_the_values_cannot_be_compared
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.num = 5
    fb.insert.num = 'alpha'
    e = assert_raises(StandardError) { fb.query('(gt num 2)').each.to_a }
    assert_includes(e.message, '(gt num 2)', e.message)
  end

  def test_decorates_an_error_inside_head_once
    ['(head 1 (eq (plus x "a") 1))', '(head 1 (never_defined x))'].each do |query|
      plain = Factbase.new
      plain.insert.x = 1
      fb = Factbase::IndexedFactbase.new(Factbase.new)
      fb.insert.x = 1
      assert_equal(
        assert_raises(StandardError) { plain.query(query).each.to_a }.message,
        assert_raises(StandardError) { fb.query(query).each.to_a }.message,
        "the indexed factbase decorated the error of #{query} differently"
      )
    end
  end

  def test_does_not_swallow_an_invalid_argument_of_a_term
    query = '(sorted 42 (exists x))'
    [Factbase.new, Factbase::IndexedFactbase.new(Factbase.new)].each do |fb|
      fb.insert.x = 1
      e = assert_raises(StandardError) { fb.query(query).each.to_a }
      assert_includes(e.message, "A symbol is expected as first argument of 'sorted'", e.message)
    end
  end

  def test_preserves_arity_errors_on_an_index_miss
    plain = Factbase.new
    plain.insert.score = 2
    indexed = Factbase::IndexedFactbase.new(plain)
    [
      '(eq score 9 5)', '(gt score 5 3)', '(gte score 5 3)', '(lt score 1 3)', '(lte score 1 3)',
      '(absent score other)', '(exists missing x)', '(one missing y)',
      '(and (eq score 9 5) (eq score 2))', '(not (eq score 2) (always))'
    ].each do |query|
      assert_equal(
        assert_raises(RuntimeError, query) { plain.query(query).count }.message,
        assert_raises(RuntimeError, query) { indexed.query(query).count }.message,
        query
      )
    end
  end

  def test_predicts_on_others
    term = Factbase::Term.new(:boom, [])
    term.redress!(Factbase::IndexedTerm, idx: {})
    assert_nil(term.predict(Factbase::Taped.new([{ 'foo' => [42] }, { 'alpha' => [] }, {}]), nil, {}))
  end
end
