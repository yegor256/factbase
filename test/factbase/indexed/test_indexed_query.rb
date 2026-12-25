# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/cached/cached_factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'

require_relative '../../test__helper'

# Query test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedQuery < Factbase::Test
  def test_a_failed_scalar_query_does_not_hide_a_later_write
    base = Factbase.new
    indexed = Factbase::IndexedFactbase.new(base)
    order = indexed.insert
    order.number = 17
    share = indexed.query('(div 120 (agg (eq region "west") (count)))')
    assert_includes(assert_raises(Factbase::Term::Wrapped) { share.one(base) }.message, 'Cannot divide by zero')
    order.region = 'west'
    assert_equal([17], base.query('(eq region "west")').map(&:number))
    assert_equal([17], indexed.query('(eq region "west")').map(&:number))
    assert_equal(120, share.one(base))
  end

  def test_invalidates_indexes_after_partial_deletion_fails
    base = Factbase.new
    indexed = Factbase::IndexedFactbase.new(base)
    [1, 2].each do |value|
      fact = indexed.insert
      fact.x = value
      fact.keep = 1
    end
    assert_equal([1, 2], indexed.query('(exists keep)').map(&:x))
    assert_raises(StandardError) { indexed.query('(assert "stop" (lt x 2))').delete! }
    fact = indexed.insert
    fact.x = 3
    fact.keep = 1
    assert_equal([2, 3], base.query('(exists keep)').map(&:x))
    assert_equal([2, 3], indexed.query('(exists keep)').map(&:x))
  end

  def test_converts_to_string
    fb = Factbase.new
    fb.insert.foo = 42
    refute_nil(Factbase::IndexedQuery.new(fb.query('(exists foo)'), {}, fb, Set.new).to_s)
  end

  def test_queries_and_updates_origin
    fb = Factbase.new
    fb.insert.foo = 42
    Factbase::IndexedQuery.new(fb.query('(exists foo)'), {}, fb, Set.new).each do |f|
      f.bar = 33
    end
    refute_empty(fb.query('(exists bar)').each.to_a)
  end

  def test_queries_many_times
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    total = 5
    total.times { fb.insert }
    total.times do
      assert_equal(5, fb.query('(always)').each.to_a.size)
    end
  end

  def test_finds_by_eq
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert
    3.times do
      assert_equal(1, fb.query('(eq foo 42)').each.to_a.size)
    end
  end

  def test_range_queries_with_mixed_types_match_plain_factbase_errors
    maps = [{ 'n' => [5] }, { 'n' => ['oops'] }]
    %w[gt gte lt lte].each do |operation|
      plain = Factbase.new(Marshal.load(Marshal.dump(maps)))
      indexed = Factbase::IndexedFactbase.new(Factbase.new(Marshal.load(Marshal.dump(maps))))
      query = "(#{operation} n 0)"
      assert_equal(
        assert_raises(RuntimeError) { plain.query(query).each.to_a }.message,
        assert_raises(RuntimeError) { indexed.query(query).each.to_a }.message
      )
    end
  end

  def test_range_queries_with_incomparable_target_match_plain_factbase_errors
    maps = [{ 'n' => [1] }, { 'n' => [3] }]
    queries = [
      "(gt n 'x')",
      "(gte n 'x')",
      "(lt n 'x')",
      "(lte n 'x')",
      "(and (and (gt n 'x') (exists n)) (exists n))"
    ]
    queries.each do |query|
      plain = Factbase.new(Marshal.load(Marshal.dump(maps)))
      indexed = Factbase::IndexedFactbase.new(Factbase.new(Marshal.load(Marshal.dump(maps))))
      assert_equal(
        assert_raises(RuntimeError) { plain.query(query).each.to_a }.message,
        assert_raises(RuntimeError) { indexed.query(query).each.to_a }.message
      )
    end
  end

  def test_fills_up_the_index
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.query('(eq x 1)').each.to_a
    assert_equal(1, idx.size, 'Index should have one entry after query')
    fb.insert
    assert_equal(1, idx.size, 'Index should be preserved after insert (incremental indexing)')
    fb.query('(eq x 1)').each.to_a
    assert_equal(1, idx.size, 'Index size should remain stable after incremental update')
  end

  def test_finds_by_eq_with_symbol
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    f = fb.insert
    f.num = 256
    f.num = 42
    fb.insert.num = 42
    fb.insert.num = 55
    fb.insert
    fb.insert
    3.times do
      assert_equal(1, fb.query('(eq 1 (agg (eq num $num) (count)))').each.to_a.size)
    end
  end

  def test_finds_by_eq_with_array
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    f = fb.insert
    f.foo = 33
    f.foo = 42
    f.foo = 1
    3.times do
      assert_equal(1, fb.query('(eq foo 42)').each.to_a.size)
    end
  end

  def test_finds_by_eq_with_agg
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.foo = 33
    fb.insert
    3.times do
      assert_equal(1, fb.query('(eq foo (agg (exists foo) (max foo)))').each.to_a.size)
    end
  end

  def test_finds_max_value
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.foo = 33
    fb.insert
    3.times do
      assert_equal(42, fb.query('(agg (exists foo) (max foo))').one)
    end
  end

  def test_finds_by_eq_with_formula
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert
    3.times do
      assert_equal(1, fb.query('(eq foo (plus 40 2))').each.to_a.size)
    end
  end

  def test_finds_by_eq_in_txn
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert
    3.times do
      fb.txn { |fbt| assert_equal(1, fbt.query('(eq foo 42)').each.to_a.size) }
    end
  end

  def test_finds_with_conjunction
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.bar = 33
    3.times do
      assert_equal(2, fb.query('(or (exists foo) (exists bar))').each.to_a.size)
    end
  end

  def test_finds_with_disjunction
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.bar = 33
    f = fb.insert
    f.foo = 42
    f.bar = 33
    3.times do
      assert_equal(1, fb.query('(and (exists foo) (exists bar))').each.to_a.size)
    end
  end

  def test_finds_with_inversion
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.bar = 33
    3.times do
      assert_equal(1, fb.query('(not (exists foo))').each.to_a.size)
    end
  end

  def test_finds_with_disjunction_in_txn
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    fb.insert.bar = 33
    f = fb.insert
    f.foo = 42
    f.bar = 33
    3.times do
      fb.txn { |fbt| assert_equal(1, fbt.query('(and (exists foo) (exists bar))').each.to_a.size) }
    end
  end

  def test_attaches_alias
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    total = 10
    total.times do |i|
      f = fb.insert
      f.foo = rand(0..10)
      f.bar = rand(0..10)
      f.xyz = i
    end
    3.times do
      assert_equal(total, fb.query('(as boom (agg (eq foo $bar) (min xyz)))').each.to_a.size)
    end
  end

  def test_joins_simple_one
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.insert.who = 4
    fb.insert.friend = 4
    assert_equal(1, fb.query('(and (exists who) (join "f<=friend" (eq friend $who)))').each.to_a.size)
    assert_equal(2, idx.size)
  end

  def test_joins_too
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    total = 10_000
    total.times do |i|
      f = fb.insert
      f.who = i
    end
    total.times do |i|
      f = fb.insert
      f.friend = i
    end
    3.times do
      assert_equal(total, fb.query('(and (exists who) (join "f<=friend" (eq friend $who)))').each.to_a.size)
    end
  end

  def test_materializes_before_iterating
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    3.times do |i|
      f = fb.insert
      f.kind = 'in'
      f.id = i
    end
    created = 0
    fb.query("(and (eq kind 'in') (empty (eq kind 'out')))").each do |_f|
      fb.insert.then { |n| n.kind = 'out' }
      created += 1
    end
    assert_equal(3, created)
  end

  def test_deletes_too
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    fb.query('(eq foo 1)').delete!
    assert_equal(0, fb.query('(always)').each.to_a.size)
  end

  def test_returns_number_of_facts_yielded
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    3.times { |i| fb.insert.x = i }
    query = fb.query('(exists x)')
    assert_equal(3, query.each { |f| f })
    assert_equal(3, query.each { |f| f })
  end

  def test_delete_preserves_index_when_zero_facts_deleted
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.insert.foo = 42
    fb.query('(eq foo 42)').each.to_a
    refute_empty(idx)
    before = idx.dup
    assert_equal(0, fb.query('(eq foo 99)').delete!)
    refute_empty(idx)
    assert_equal(before, idx)
    assert_equal(before.keys, idx.keys)
  end

  def test_delete_clears_index_when_facts_deleted
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.insert.foo = 42
    fb.query('(eq foo 42)').each.to_a
    refute_empty(idx)
    assert_equal(1, fb.query('(eq foo 42)').delete!)
    assert_empty(idx)
  end

  def test_indexed_query_delete_direct_preserves_index_when_nothing_deleted
    raw = Factbase.new
    raw.insert.foo = 10
    idx = {}
    fresh = Set.new
    indexed = Factbase::IndexedFactbase.new(raw, idx, fresh)
    indexed.query('(eq foo 10)').each.to_a
    refute_empty(idx)
    before = idx.dup
    query = Factbase::IndexedQuery.new(raw.query('(eq foo 20)'), idx, indexed, fresh)
    assert_equal(0, query.delete!)
    assert_equal(0, query.each.to_a.size)
    assert_equal(before, idx)
    assert_equal(before.keys, idx.keys)
  end

  def test_delete_zero_facts_keeps_index_usable_for_subsequent_queries
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    fb.insert.bar = 'hello'
    fb.insert.bar = 'world'
    assert_equal(1, fb.query('(eq bar "hello")').each.to_a.size)
    refute_empty(idx)
    before = idx.size
    assert_equal(0, fb.query('(eq bar "nonexistent")').delete!)
    assert_equal(before, idx.size)
    assert_equal(before, idx.keys.size)
    assert_equal(1, fb.query('(eq bar "world")').each.to_a.size)
    assert_equal(1, fb.query('(eq bar "hello")').each.to_a.size)
  end

  def test_delete_clears_fresh_even_when_zero_facts_deleted
    fresh = Set.new
    fb = Factbase::IndexedFactbase.new(Factbase.new, {}, fresh)
    fb.insert.foo = 1
    assert_equal(1, fresh.size)
    assert_equal(0, fb.query('(eq foo 99)').delete!)
    assert_empty(fresh)
  end
end
