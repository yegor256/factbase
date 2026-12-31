# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase'
require_relative '../../lib/factbase/taped'

require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestTaped < Factbase::Test
  def test_distinguishes_nil_pattern_from_no_pattern
    values = Factbase::Taped::TapedArray.new([1], 1, [])
    refute(values.any?(nil))
    assert_predicate(values, :any?)
    assert(values.any?(Integer))
    refute(values.any? { |value| value > 1 })
    assert(Factbase::Taped::TapedArray.new([false], 1, []).any?(false))
  end

  def test_keeps_nil_pattern_results_after_transaction_copy
    base = Factbase.new
    base.insert.x = 1
    refute(base.each.first['x'].any?(nil))
    base.txn do |tx|
      refute(tx.each.first['x'].any?(nil))
      tx.query('(always)').each { |fact| fact.trigger = 1 }
      refute(tx.each.first['x'].any?(nil))
      assert_predicate(tx.each.first['x'], :any?)
    end
    refute(base.each.first['x'].any?(nil))
  end

  def test_tracks_insertion
    t = Factbase::Taped.new([])
    t << {}
    assert_equal(1, t.inserted.size)
  end

  def test_checks_for_emptiness
    refute_empty(Factbase::Taped.new([{ foo: 'yes' }]))
  end

  def test_joins_with_non_empty
    t = Factbase::Taped.new([{ foo: 'yes' }])
    t &= [{ bar: 'no' }]
    assert_equal(0, t.size)
  end

  def test_joins_with_empty
    t = Factbase::Taped.new([{ foo: 'yes' }])
    t &= []
    assert_equal(0, t.size)
  end

  def test_disjoins_with_empty
    t = Factbase::Taped.new([{ bar: 'oops' }])
    t |= []
    assert_equal(1, t.size)
  end

  def test_disjoins_with_non_empty
    t = Factbase::Taped.new([{ bar: 'oops' }])
    t |= [{ bar: 'no' }]
    assert_equal(2, t.size)
  end

  def test_tracks_deletion
    t = Factbase::Taped.new([{ x: 1 }, { x: 2 }])
    t.delete_if { |m| m[:x] == 1 }
    assert_equal(1, t.deleted.size)
  end

  def test_tracks_addition
    h = { f: 5 }
    t = Factbase::Taped.new([h])
    t.each do |m|
      m[:bar] = 66
    end
    assert_equal(1, t.added.size)
    assert_equal(h.object_id, t.added.first)
  end

  def test_tracks_addition_uniquely
    t = Factbase::Taped.new([{ f: 5 }])
    t.each do |m|
      m[:bar] = 66
      m[:foo] = 77
    end
    assert_equal(1, t.added.size)
  end

  def test_tracks_factbase
    t = Factbase::Taped.new([])
    fb = Factbase.new(t)
    fb.insert
    fb.query('(always)').each do |f|
      f.foo = 42
      f.foo = 5
    end
    fb.query('(always)').delete!
    assert_equal(1, t.inserted.size)
    assert_equal(1, t.added.size)
    assert_equal(1, t.deleted.size)
  end

  def test_returns_itself_from_append_so_chaining_works
    origin = [1]
    added = []
    Factbase::Taped::TapedArray.new(origin, 1, added) << 2 << 3
    assert_equal([1, 2, 3], origin)
    assert_equal([1], added.uniq)
  end

  def test_keeps_chained_appends_after_transaction_copy
    fb = Factbase.new
    fb.insert.foo = 1
    fb.txn do |tx|
      tx.query('(never)').delete!
      tx.each do |map|
        (map['foo'] << 2) << 3
      end
    end
    assert_equal([1, 2, 3], fb.each.first['foo'])
  end

  def test_gives_a_copy_from_to_a_of_an_array
    values = [20]
    Factbase::Taped::TapedArray.new(values, 1, []).to_a << 30
    assert_equal([20], values)
  end

  def test_iterates_taped_values_without_leaking_strings
    row = { 'name' => [+'one', +'two'] }
    tape = Factbase::Taped.new([row])
    rows = tape.each
    assert_kind_of(Enumerator, rows)
    entries = rows.first['name'].each
    assert_kind_of(Enumerator, entries)
    assert_equal(%w[one two], entries.to_a)
    assert_raises(FrozenError) { entries.first.replace('other') }
    assert_equal(%w[one two], row['name'])
    assert_empty(tape.added)
  end

  def test_records_the_append_after_iterating_the_values
    row = { 'rank' => [1, 2] }
    tape = Factbase::Taped.new([row])
    ranks = tape.each.first['rank']
    later = ranks.each
    assert_equal([1, 2], later.to_a)
    seen = []
    wrapper = ranks.each { |rank| seen << rank }
    assert_equal([1, 2], seen)
    assert_same(ranks, wrapper)
    assert_empty(tape.added)
    wrapper << 3
    assert_equal([1, 2, 3], later.to_a)
    assert_equal([1, 2, 3], row['rank'])
    assert_equal([row.object_id], tape.added)
    assert_empty(tape.inserted)
    assert_empty(tape.deleted)
  end

  def test_sorts_hash_without_block
    seed = Random.new_seed
    rnd = Random.new(seed)
    names = Array.new(rnd.rand(2..8)) { |i| "p#{i}#{[*'a'..'z'].sample(rnd.rand(1..8), random: rnd).join}" }
    map = names.shuffle(random: rnd).to_h { |n| [n, [rnd.rand(1..1000)]] }
    assert_equal(
      map.sort, Factbase::Taped::TapedHash.new(map, []).sort,
      "taped hash of #{names.inspect} was not sorted by its keys, seed #{seed}"
    )
  end

  def test_keeps_imported_string_read_by_index_after_rollback
    assert_equal('до', mutated { |f| f['name'][0] }, 'a string read by index changed after rollback')
  end

  def test_keeps_imported_string_read_through_each_after_rollback
    assert_equal('до', mutated { |f| f['name'].each.to_a[0] }, 'a string read through each changed after rollback')
  end

  def test_keeps_imported_string_read_through_to_a_after_rollback
    assert_equal('до', mutated { |f| f['name'].to_a[0] }, 'a string read through to_a changed after rollback')
  end

  def test_keeps_imported_string_seen_by_any_after_rollback
    assert_equal(
      'до', mutated { |f| f['name'].any? { |v| v.replace('после') } }, 'a string seen by any changed after rollback'
    )
  end

  def test_reads_elements_by_index
    taped = Factbase::Taped.new([{ 'x' => [10] }, { 'x' => [20] }])
    assert_equal({ 'x' => [10] }, taped[0])
    assert_equal({ 'x' => [20] }, taped[-1])
    assert_nil(taped[5])
  end

  def test_evaluates_first_and_nth_on_taped_maps
    fb = Factbase.new(Factbase::Taped.new([{ 'x' => [10] }, { 'x' => [20] }]))
    assert_equal([10], fb.query('(first x)').one)
    assert_equal([20], fb.query('(nth 1 x)').one)
  end

  private

  def mutated
    fb = Factbase.new
    fb.import(Factbase.new.tap { |s| s.insert.name = 'до' }.export)
    fb.txn do |t|
      t.query('(always)').each { |f| f.mark = 1 }
      begin
        yield(t.query('(always)').each.first).to_s.replace('после')
      rescue FrozenError
        nil
      end
      raise(Factbase::Rollback)
    end
    fb.query('(always)').each.first.name
  end
end
