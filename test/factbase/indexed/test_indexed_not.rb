# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../../lib/factbase/indexed/indexed_not'
require_relative '../../../lib/factbase/indexed/indexed_term'
require_relative '../../../lib/factbase/lazy_taped'
require_relative '../../../lib/factbase/taped'
require_relative '../../../lib/factbase/term'

require_relative '../../test__helper'

# Indexed term 'not' test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedNot < Factbase::Test
  def test_predicts_on_not_returns_nil
    term = Factbase::Term.new(:not, [Factbase::Term.new(:some, [:bar, 22])])
    term.redress!(Factbase::IndexedTerm, idx: {})
    assert_nil(term.predict(Factbase::Taped.new([{ 'foo' => [21] }]), nil, {}))
  end

  def test_predicts_on_not_with_array
    _assert_not { |input| input }
  end

  def test_predicts_on_not_with_taped
    _assert_not { |input| Factbase::Taped.new(input) }
  end

  def test_predicts_on_not_with_lazy_taped
    _assert_not { |input| Factbase::LazyTaped.new(input) }
  end

  def test_predict_decorator_persistence
    [
      { input: [{ 'foo' => [1] }], expected: Array },
      { input: Factbase::Taped.new([{ 'foo' => [1] }]), expected: Factbase::Taped },
      { input: Factbase::LazyTaped.new([{ 'foo' => [1] }]), expected: Factbase::Taped }
    ].each do |c|
      term = Factbase::Term.new(:not, [Factbase::Term.new(:eq, [:foo, 42])])
      term.redress!(Factbase::IndexedTerm, idx: {})
      n = term.predict(c[:input], nil, {})
      assert_kind_of(c[:expected], n, "Expect #{c[:expected]}, but got #{n.class}")
    end
  end

  def test_answers_each_set_of_params_on_its_own
    origin = Factbase.new
    origin.insert.foo = 1
    origin.insert.foo = 2
    fb = Factbase::IndexedFactbase.new(origin)
    query = fb.query('(not (eq foo $x))')
    assert_equal([2], query.each(fb, { 'x' => 1 }).to_a.map { |f| f['foo'].first })
    assert_equal(
      [1], query.each(fb, { 'x' => 2 }).to_a.map { |f| f['foo'].first },
      'the prediction of the first parameter must not be reused for the second one'
    )
    assert_equal([2], query.each(fb, { 'x' => 1 }).to_a.map { |f| f['foo'].first })
  end

  def test_reuses_index_entry_of_same_query
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.insert.foo = 1
    fb.insert.foo = 2
    3.times { fb.query('(not (eq foo 1))').each.to_a }
    assert_equal(1, idx.keys.count { |k| k[2] == :not }, 'each run of the same query must reuse one entry')
  end

  def test_shares_one_complement_slot_across_distinct_literals
    index = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, index)
    ids = (1..20).to_a
    ids.each { |id| fb.insert.id = id }
    (ids + [1]).each do |literal|
      assert_equal(ids - [literal], fb.query("(not (eq id #{literal}))").map(&:id))
    end
    assert_equal(1, index.keys.count { |key| key[2] == :not })
  end

  def test_keeps_one_entry_for_many_params
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    50.times { |i| fb.insert.x = i }
    q = fb.query('(not (eq x $v))')
    20.times { |i| assert_equal(49, q.each(fb, v: [i]).to_a.size) }
    assert_operator(idx.size, :<, 5, 'a new index entry was kept for every value of the param')
  end

  def test_reuses_complements_with_nested_and_sibling_negations
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    (1..3).each { |id| fb.insert.id = id }
    queries = {
      '(not (not (eq id 1)))' => [1],
      '(not (eq id 2))' => [1, 3],
      '(and (not (eq id 1)) (not (eq id 2)))' => [3],
      '(or (not (eq id 1)) (not (eq id 2)))' => [1, 2, 3]
    }
    3.times do
      queries.each { |query, ids| assert_equal(ids, fb.query(query).map(&:id).sort!) }
    end
    fb.insert.id = 4
    assert_equal([3, 4], fb.query('(and (not (eq id 1)) (not (eq id 2)))').map(&:id))
    fb.query('(eq id 3)').each { |fact| fact.id = 1 }
    assert_equal([4], fb.query('(and (not (eq id 1)) (not (eq id 2)))').map(&:id))
  end

  def test_does_not_reuse_stale_prediction_when_array_param_mutated
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.x = 1
    fb.insert.x = 2
    query = fb.query('(not (eq x $v))')
    values = [1]
    assert_equal([2], query.each(fb, v: values).to_a.map { |f| f['x'].first })
    values.replace([2])
    assert_equal([1], query.each(fb, v: values).to_a.map { |f| f['x'].first })
  end

  def test_does_not_reuse_stale_prediction_when_string_param_mutated
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.name = 'alice'
    fb.insert.name = 'bob'
    query = fb.query('(not (eq name $n))')
    val = +'alice'
    assert_equal(['bob'], query.each(fb, n: [val]).to_a.map { |f| f['name'].first })
    val.replace('bob')
    assert_equal(['alice'], query.each(fb, n: [val]).to_a.map { |f| f['name'].first })
  end

  def test_does_not_reuse_stale_prediction_with_hash_params
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.x = 10
    fb.insert.x = 20
    query = fb.query('(not (eq x $v))')
    params = { 'v' => [10] }
    assert_equal([20], query.each(fb, params).to_a.map { |f| f['x'].first })
    params['v'].replace([20])
    assert_equal([10], query.each(fb, params).to_a.map { |f| f['x'].first })
  end

  private

  def _assert_not
    [
      { input: [{ 'foo' => [42] }, { 'bar' => [1] }], expected: 1 },
      { input: [{ 'foo' => [42] }, { 'foo' => [42, 1] }], expected: 0 },
      { input: [{ 'foo' => [1] }, { 'bar' => [1] }, { 'bar' => [1] }], expected: 3 }
    ].each do |c|
      maps = yield(c[:input])
      term = c[:term] || Factbase::Term.new(:not, [Factbase::Term.new(:eq, [:foo, 42])])
      term.redress!(Factbase::IndexedTerm, idx: {})
      assert_equal(c[:expected], term.predict(maps, nil, {}).size, "Failed for #{maps.class}")
    end
  end
end
