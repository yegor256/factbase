# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase'
require_relative '../../lib/factbase/indexed/indexed_factbase'
require_relative '../../lib/factbase/lazy_taped'

require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestLazyTaped < Factbase::Test
  def test_copied_state
    t = Factbase::LazyTaped.new([{ 'foo' => [1] }])
    refute_predicate(t, :copied?)
    t.each { |m| m['foo'] }
    refute_predicate(t, :copied?)
    t << { 'bar' => [2] }
    refute_predicate(t, :copied?)
    t.delete_if { |m| m['foo'] == [1] }
    assert_predicate(t, :copied?)
  end

  def test_tracks_insertion
    t = Factbase::LazyTaped.new([])
    t << {}
    assert_equal(1, t.inserted.size)
  end

  def test_does_not_copy_on_read
    t = Factbase::LazyTaped.new([{ foo: [1, 2] }])
    assert_equal(1, t.size)
    t.each { |m| m['foo'] }
    refute_predicate(t, :copied?)
  end

  def test_reads_an_indexed_selection_without_copying_the_transaction
    tape = Factbase::LazyTaped.new((1..20).map { |i| { 'id' => [i], 'tag' => [i % 2] } })
    fb = Factbase::IndexedFactbase.new(Factbase.new(tape))
    assert_equal([3], fb.query('(and (eq id 3) (eq tag 1))').each.map(&:id))
    assert_equal([3, 5], fb.query('(or (eq id 3) (eq id 5))').each.map(&:id))
    assert_equal((1..19).to_a, fb.query('(not (eq id 20))').each.map(&:id))
    assert_empty(fb.query('(eq id 21)').each.to_a)
    refute_predicate(tape, :copied?)
  end

  def test_copies_the_first_write_through_an_indexed_selection
    maps = [{ 'id' => [5], 'tag' => [1] }, { 'id' => [7] }]
    tape = Factbase::LazyTaped.new(maps)
    fb = Factbase::IndexedFactbase.new(Factbase.new(tape))
    first = fb.query('(eq id 5)').each.first
    second = fb.query('(eq id 5)').each.first
    assert_equal(first['tag'], second['tag'])
    refute_predicate(tape, :copied?)
    first.tag = 2
    assert_predicate(tape, :copied?)
    assert_equal([1, 2], second['tag'])
    assert_equal([1], maps.first['tag'])
    assert_equal([tape.to_a.first.object_id], tape.added)
  end

  def test_finds_the_staged_map_after_repacking_a_selection
    maps = [{ 'x' => [1] }, { 'x' => [2] }]
    tape = Factbase::LazyTaped.new(maps)
    view = tape.repack(maps).repack([maps.last])
    refute_predicate(tape, :copied?)
    view.each.first['x'] << 3
    staged = view.find_by_object_id(tape.added.fetch(0))
    assert_same(tape.to_a.last, staged)
    assert_equal([2, 3], staged.fetch('x'))
    assert_equal([2], maps.last.fetch('x'))
    assert_nil(view.find_by_object_id(tape.to_a.first.object_id))
  end

  def test_keeps_a_repacked_mutable_array_off_the_original_maps
    maps = [{ 'x' => [1] }]
    tape = Factbase::LazyTaped.new(maps)
    exposed = tape.repack(maps).to_a
    exposed.first['x'] << 2
    assert_equal([1], maps.first.fetch('x'))
    assert_equal([1, 2], tape.to_a.first.fetch('x'))
    assert_predicate(tape, :copied?)
    exposed.clear
    assert_equal(1, maps.size)
  end

  def test_keeps_a_repacked_deletion_block_off_the_original_maps
    maps = [{ 'x' => [1] }]
    tape = Factbase::LazyTaped.new(maps)
    tape.repack(maps).delete_if do |map|
      map['x'] << 2
      true
    end
    assert_equal([{ 'x' => [1] }], maps)
    assert_predicate(tape, :copied?)
  end

  def test_rolls_back_a_write_to_an_indexed_selection
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.x = 1
    assert_equal(
      0,
      fb.txn do |txn|
        txn.query('(eq x 1)').each.first.x = 2
        assert_equal([1, 2], txn.query('(eq x 2)').each.first['x'])
        throw(:rollback)
      end.to_i
    )
    assert_equal([1], fb.query('(eq x 1)').each.first['x'])
    assert_empty(fb.query('(eq x 2)').each.to_a)
  end

  def test_does_not_copy_on_insert
    t = Factbase::LazyTaped.new([{ foo: [1] }])
    t << { bar: [2] }
    refute_predicate(t, :copied?)
    assert_equal(2, t.size)
  end

  def test_copies_on_property_set
    original = [{ 'foo' => [1] }]
    t = Factbase::LazyTaped.new(original)
    t.each { |m| m['bar'] = 42 }
    assert_predicate(t, :copied?)
    assert_equal(1, t.added.size)
    assert_nil(original[0]['bar'], 'Original should not be modified')
  end

  def test_copies_on_array_append
    original = [{ 'foo' => [1] }]
    t = Factbase::LazyTaped.new(original)
    t.each { |m| m['foo'] << 2 }
    assert_predicate(t, :copied?)
    assert_equal(1, t.added.size)
    assert_equal([1], original[0]['foo'], 'Original should not be modified')
    assert_equal([1, 2], t.find_by_object_id(t.added.first)['foo'], 'Copied version should have the new value')
  end

  def test_copies_on_delete
    t = Factbase::LazyTaped.new([{ foo: [1] }, { bar: [2] }])
    t.delete_if { |m| m[:foo] }
    assert_predicate(t, :copied?)
    assert_equal(1, t.deleted.size)
    assert_equal(1, t.size)
  end

  def test_joins_with_empty
    t = Factbase::LazyTaped.new([{ foo: 'yes' }])
    t &= []
    assert_equal(0, t.size)
  end

  def test_joins_with_non_empty
    t = Factbase::LazyTaped.new([{ foo: 'yes' }])
    t &= [{ bar: 'no' }]
    assert_equal(0, t.size)
  end

  def test_disjoins_with_empty
    t = Factbase::LazyTaped.new([{ bar: 'oops' }])
    t |= []
    assert_equal(1, t.size)
  end

  def test_disjoins_with_non_empty
    t = Factbase::LazyTaped.new([{ bar: 'oops' }])
    t |= [{ bar: 'no' }]
    assert_equal(2, t.size)
  end

  def test_to_a_without_copy
    original = [{ foo: 1 }, { bar: 2 }]
    assert_equal(original, Factbase::LazyTaped.new(original).to_a)
  end

  def test_to_a_after_modification
    t = Factbase::LazyTaped.new([{ 'foo' => [1] }])
    t.each { |m| m['bar'] = 42 }
    arr = t.to_a
    assert_equal(1, arr.size)
    assert_equal(42, arr[0]['bar'])
  end

  def test_find_by_object_id
    t = Factbase::LazyTaped.new([])
    map = { 'test' => [1] }
    t << map
    assert_equal(map, t.find_by_object_id(map.object_id))
  end

  def test_enumerable_without_block
    enum = Factbase::LazyTaped.new([{ a: 1 }, { b: 2 }]).each
    assert_instance_of(Enumerator, enum)
    assert_equal(2, enum.count)
  end

  def test_tracks_addition_uniquely
    t = Factbase::LazyTaped.new([{ 'f' => [5] }])
    t.each do |m|
      m['bar'] = 66
      m['foo'] = 77
    end
    assert_equal(1, t.added.size)
  end

  def test_array_uniq_triggers_copy
    original = [{ 'foo' => [1, 1, 2] }]
    t = Factbase::LazyTaped.new(original)
    t.each { |m| m['foo'].uniq! }
    assert_predicate(t, :copied?)
    assert_equal(1, t.added.size)
    assert_equal([1, 1, 2], original[0]['foo'], 'Original should not be modified')
  end

  def test_array_any
    t = Factbase::LazyTaped.new([{ 'foo' => [1, 2, 3] }])
    found = false
    t.each { |m| found = m['foo'].any?(2) }
    assert(found)
  end

  def test_array_index_access
    t = Factbase::LazyTaped.new([{ 'foo' => [10, 20, 30] }])
    result = nil
    t.each { |m| result = m['foo'][1] }
    assert_equal(20, result)
  end

  def test_array_to_a
    t = Factbase::LazyTaped.new([{ 'foo' => [1, 2] }])
    arr = nil
    t.each { |m| arr = m['foo'].to_a }
    assert_equal([1, 2], arr)
  end

  def test_array_each_enumerable
    t = Factbase::LazyTaped.new([{ 'foo' => [1, 2, 3] }])
    sum = 0
    t.each { |m| m['foo'].each { |v| sum += v } }
    assert_equal(6, sum)
  end

  def test_hash_keys
    t = Factbase::LazyTaped.new([{ 'foo' => [1], 'bar' => [2] }])
    keys = nil
    t.each { |m| keys = m.keys }
    assert_equal(%w[foo bar], keys)
  end

  def test_hash_map
    t = Factbase::LazyTaped.new([{ 'foo' => [1], 'bar' => [2] }])
    result = nil
    t.each { |m| result = m.transform_values(&:first) }
    assert_equal({ 'foo' => 1, 'bar' => 2 }, result)
  end

  def test_read_only_txn_does_not_copy
    fb = Factbase.new
    fb.insert.foo = 42
    fb.insert.bar = 55
    assert_equal(
      0,
      fb.txn do |fbt|
        fbt.query('(always)').each.to_a
      end.to_i, 'Read-only transaction should not trigger copy'
    )
  end

  def test_modifying_txn_copies_lazily
    fb = Factbase.new
    fb.insert.foo = 42
    assert_equal(
      1,
      fb.txn do |fbt|
        fbt.query('(always)').each { |f| f.bar = 99 }
      end.to_i
    )
    fact = fb.query('(always)').each.to_a.first
    assert_equal(42, fact.foo)
    assert_equal(99, fact.bar)
  end

  def test_insert_in_txn
    fb = Factbase.new
    assert_equal(
      1,
      fb.txn do |fbt|
        fbt.insert.foo = 123
      end.to_i
    )
    assert_equal(1, fb.size)
    assert_equal(123, fb.query('(always)').each.to_a.first.foo)
  end

  def test_delete_in_txn
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 2
    assert_equal(
      1,
      fb.txn do |fbt|
        fbt.query('(eq foo 1)').delete!
      end.to_i
    )
    assert_equal(1, fb.size)
    assert_equal(2, fb.query('(always)').each.to_a.first.foo)
  end

  def test_modifies_two_equal_facts_in_txn
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 1
    fb.txn do |fbt|
      fbt.query('(exists foo)').each { |f| f.bar = 2 }
    end
    assert_equal(2, fb.size)
    assert_equal(2, fb.query('(exists bar)').each.to_a.size)
  end

  def test_deletes_two_equal_facts_in_txn
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 1
    assert_equal(
      2,
      fb.txn do |fbt|
        fbt.query('(exists foo)').delete!
      end.to_i
    )
    assert_equal(0, fb.size)
  end

  def test_rollback_does_not_modify
    fb = Factbase.new
    fb.insert.foo = 42
    fb.txn do |fbt|
      fbt.query('(always)').each { |f| f.bar = 99 }
      raise(Factbase::Rollback)
    end
    fact = fb.query('(always)').each.to_a.first
    assert_equal(42, fact.foo)
    assert_raises(StandardError) { fact.bar }
  end

  def test_unsafe_each_in_txn
    fb = Factbase.new
    (1..5).each { |i| fb.insert.id = i }
    seen = []
    fb.txn do |fbt|
      (6..9).each { |i| fbt.insert.id = i }
      fbt.query('(always)').each do |f|
        f.tag = 'foo' if f.id == 4
        fbt.insert.id = 10 if f.id == 4
        seen << f.id
      end
      assert_equal((1..10).to_a, seen)
      assert_equal(10, fbt.size)
    end
  end

  def test_safe_each_in_txn
    fb = Factbase.new
    (1..10).each { |i| fb.insert.id = i }
    seen = []
    fb.txn do |fbt|
      fbt.query('(always)').to_a.each do |f|
        seen << f.id
        f.tag = 'foo' if f.id == 4
        fbt.query("(eq id #{f.id - 1})").delete!
        fbt.insert.id = 99
        fbt.query("(eq id #{f.id})").delete!
      end
      assert_equal((1..10).to_a, seen)
      assert_equal(10, fb.size)
      assert_equal(10, fbt.query('(eq id 99)').each.to_a.size)
    end
  end

  def test_deletes_every_fact_while_walking_a_copied_txn
    fb = Factbase.new
    4.times { |i| fb.insert.id = i + 1 }
    churn =
      fb.txn do |fbt|
        fbt.query('(eq id 1)').each { |f| f.changed = true }
        fbt.each { |f| fbt.query("(eq id #{f['id'][0]})").delete! }
      end
    assert_equal(4, churn.deleted, churn.to_s)
    assert_equal(0, fb.size)
  end

  def test_deletes_a_fact_inserted_in_txn_while_walking_with_each
    fb = Factbase.new
    3.times { |i| fb.insert.id = i + 1 }
    fb.txn do |fbt|
      fbt.insert.id = 4
      fbt.each { |m| fbt.query("(eq id #{m['id'][0]})").delete! }
    end
    assert_equal(0, fb.size, 'a fact inserted in the txn was skipped by each after a delete')
  end

  def test_deletes_a_fact_inserted_in_txn_while_walking_a_query
    fb = Factbase.new
    3.times { |i| fb.insert.id = i + 1 }
    fb.txn do |fbt|
      fbt.insert.id = 4
      fbt.query('(always)').each { |f| fbt.query("(eq id #{f.id})").delete! }
    end
    assert_equal(0, fb.size, 'a fact inserted in the txn was skipped by a query after a delete')
  end

  def test_visits_every_inserted_fact_after_deleting_many_ahead
    seed = Random.new_seed
    total = Random.new(seed).rand(2..20)
    fb = Factbase.new
    total.times { |i| fb.insert.id = i }
    seen = []
    fb.txn do |fbt|
      fbt.insert.id = -1
      fbt.insert.id = -2
      fbt.each do |m|
        fbt.query("(gt id #{m['id'][0]})").delete! if m['id'][0].zero?
        seen << m['id'][0]
      end
    end
    assert_equal([-1, -2], seen.last(2), "facts inserted in txn were skipped, seed #{seed}")
  end

  def test_reads_negative_positions_across_the_staged_maps
    tape = Factbase::LazyTaped.new([{ 'a' => [1] }, { 'a' => [2] }])
    tape << { 'a' => [3] }
    assert_equal([[3], [2], [1]], [tape[-1]['a'], tape[-2]['a'], tape[-3]['a']])
    assert_nil(tape[-4])
  end

  def test_keeps_late_write_to_a_fact_left_unchanged_by_txn
    fb = Factbase.new
    fb.insert.id = 1
    fb.insert.id = 2
    kept = {}
    fb.txn do |fbt|
      fbt.query('(always)').each { |f| kept[f.id] = f }
      kept[1].seen = true
    end
    kept[1].late = 1
    kept[2].late = 2
    assert_equal([1, 2], fb.query('(exists late)').each.map(&:id).sort!, 'a write after the commit is lost')
  end

  def test_keeps_late_write_after_rollback
    fb = Factbase.new
    fb.insert.id = 1
    kept = nil
    fb.txn do |fbt|
      kept = fbt.query('(always)').each.first
      kept.seen = true
      throw(:rollback)
    end
    kept.late = 1
    assert_equal([1], fb.query('(exists late)').each.map(&:id), 'a write after the rollback is lost')
    assert_empty(fb.query('(exists seen)').each.to_a, 'a write inside the rolled back txn is kept')
  end

  def test_keeps_late_write_through_a_fact_taken_after_copying
    fb = Factbase.new
    fb.insert.id = 1
    fb.insert.id = 2
    kept = nil
    fb.txn do |fbt|
      fbt.query('(never)').delete!
      kept = fbt.query('(eq id 2)').each.first
    end
    kept.late = 2
    assert_equal([2], fb.query('(exists late)').each.map(&:id), 'a write after the commit is lost')
  end

  def test_keeps_late_write_through_a_fact_taken_after_copying_and_rolled_back
    fb = Factbase.new
    fb.insert.id = 1
    kept = nil
    fb.txn do |fbt|
      fbt.query('(never)').delete!
      kept = fbt.query('(always)').each.first
      kept.seen = true
      throw(:rollback)
    end
    kept.late = 1
    assert_equal([1], fb.query('(exists late)').each.map(&:id), 'a write after the rollback is lost')
    assert_empty(fb.query('(exists seen)').each.to_a, 'a write inside the rolled back txn is kept')
  end
end
