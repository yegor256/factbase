# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'loog'
require 'threads'
require_relative '../lib/factbase'
require_relative '../lib/factbase/inv'
require_relative '../lib/factbase/logged'
require_relative '../lib/factbase/pre'
require_relative '../lib/factbase/rules'
require_relative '../lib/factbase/sync/sync_factbase'
require_relative '../lib/fuzz'
require_relative 'test__helper'

# Factbase main module test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestFactbase < Factbase::Test
  def test_does_not_write_an_amount_to_every_missing_key_in_a_default_hash
    map = { 'id' => [1] }
    map.default = []
    fb = Factbase.new([map])
    fb.query('(always)').first.amount = 9
    assert_equal(0, fb.query('(eq other 9)').count)
    assert_equal([9], fb.each.first.fetch('amount'))
    assert_empty(map.default)
    copy = Factbase.new
    copy.import(fb.export)
    assert_equal(9, copy.query('(always)').first.amount)
  end

  def test_queries_do_not_create_properties_in_a_default_hash
    map = Hash.new { |hash, key| hash[key] = [] }
    map['id'] << 1
    fb = Factbase.new([map])
    assert_equal(0, fb.query('(exists amount)').count)
    assert_equal(['id'], map.keys)
    assert_equal(['id'], fb.each.first.keys)
    copy = Factbase.new
    copy.import(fb.export)
    assert_equal(1, copy.query('(always)').first.id)
  end

  def test_injects_data_correctly
    maps = []
    fb = Factbase.new(maps)
    fb.insert
    f = fb.insert
    f.foo = 1
    f.bar = 2
    f.bar = 3
    assert_equal(2, maps.size)
    assert_equal(0, maps[0].size)
    assert_equal(2, maps[1].size)
    assert_equal([1], maps[1]['foo'])
    assert_equal([2, 3], maps[1]['bar'])
  end

  def test_queries_symbol_keys_without_changing_the_initial_maps
    map = { foo: [1] }.freeze
    found = Factbase.new([map].freeze).query('(exists foo)').each.first
    refute_nil(found)
    assert_equal([1], found[:foo])
    assert_equal([1], found['foo'])
    assert_equal(%w[foo], found.all_properties)
    assert_equal({ foo: [1] }, map)
  end

  def test_imports_symbol_keys_alongside_existing_facts
    fb = Factbase.new
    fb.insert.bar = 2
    fb.import(Marshal.dump([{ foo: [1] }]))
    assert_equal(2, fb.size)
    assert_equal([1], fb.query('(eq foo 1)').each.first[:foo])
    assert_equal([2], fb.query('(exists bar)').each.first['bar'])
    fb.txn do |tx|
      tx.query('(exists foo)').each { |fact| fact.foo = 3 }
    end
    assert_equal([1, 3], fb.query('(exists foo)').each.first['foo'])
  end

  def test_keeps_string_maps_when_other_maps_have_symbol_keys
    plain = { 'bar' => [2] }
    fb = Factbase.new([{ foo: [1] }, plain])
    assert_equal([1], fb.query('(eq foo 1)').each.first['foo'])
    assert_same(plain, fb.each.to_a.last)
    fb.query('(exists bar)').each { |fact| fact.bar = 3 }
    assert_equal([2, 3], plain['bar'])
  end

  def test_refuses_ambiguous_symbol_and_string_properties
    map = { foo: [1], 'foo' => [2] }
    assert_includes(assert_raises(ArgumentError) { Factbase.new([map]) }.message, 'duplicate property')
    fb = Factbase.new
    fb.insert.bar = 3
    assert_raises(ArgumentError) { fb.import(Marshal.dump([map])) }
    assert_equal(1, fb.size)
    assert_equal({ foo: [1], 'foo' => [2] }, map)
  end

  def test_query_many_times
    total = 5
    fb = Factbase::Fuzz.make(total)
    total.times do
      assert_equal(total, fb.query('(always)').each.to_a.size)
    end
  end

  def test_converts_query_to_term
    assert_equal('(eq foo 42)', Factbase.new.to_term('(eq foo 42)').to_s)
  end

  def test_query_rejects_non_query_objects
    [nil, 42].each do |invalid|
      assert_includes(
        assert_raises(ArgumentError) { Factbase.new.query(invalid) }.message,
        "while #{invalid.class} provided"
      )
    end
  end

  def test_simple_setting
    fb = Factbase.new
    fb.insert
    fb.insert.bar = 88
    found = 0
    fb.query('(exists bar)').each do |f|
      assert_predicate(f.bar, :positive?)
      f.foo = 42
      assert_equal(42, f.foo)
      found += 1
    end
    assert_equal(1, found)
    assert_equal(2, fb.size)
  end

  def test_modify_via_query
    fb = Factbase.new
    fb.insert.bar = 1
    fb.query('(exists bar)').each do |f|
      f.bar = 42
      assert_equal(2, f['bar'].size)
    end
    found = 0
    fb.query('(always)').each do |f|
      assert_equal(2, f['bar'].size)
      found += 1
    end
    assert_equal(1, found)
    assert_equal(2, fb.query('(always)').each.to_a[0]['bar'].size)
  end

  def test_serialize_and_deserialize
    f1 = Factbase.new
    f2 = Factbase.new
    f1.insert.foo = 42
    Tempfile.open do |f|
      File.binwrite(f.path, f1.export)
      f2.import(File.binread(f.path))
    end
    assert_equal(1, f2.query('(eq foo 42)').each.to_a.size)
  end

  def test_import_from_indexed_factbase
    require_relative('../lib/factbase/indexed/indexed_factbase')
    fb1 = Factbase::IndexedFactbase.new(Factbase.new)
    fb1.insert.foo = 42
    fb1.insert.bar = 13
    fb2 = Factbase.new
    fb2.import(fb1.export)
    assert_equal(2, fb2.size)
    assert_equal(1, fb2.query('(eq foo 42)').each.to_a.size)
    assert_equal(1, fb2.query('(eq bar 13)').each.to_a.size)
  end

  def test_reads_from_empty_file
    fb = Factbase.new
    Tempfile.open do |f|
      File.binwrite(f.path, '')
      assert_includes(
        assert_raises(StandardError) do
          fb.import(File.binread(f.path))
        end.message, 'cannot load a factbase'
      )
    end
  end

  def test_import_rejects_nil
    assert_includes(
      assert_raises(StandardError) { Factbase.new.import(nil) }.message,
      'The input is nil, cannot load a factbase'
    )
  end

  def test_empty_or_not
    fb = Factbase.new
    assert_equal(0, fb.size)
    fb.insert
    assert_equal(1, fb.size)
  end

  def test_txn_returns_boolean
    fb = Factbase.new
    assert_equal(1, fb.txn(&:insert).to_i)
    assert_equal(1, fb.txn { |fbt| fbt.insert.bar = 42 }.to_i)
    assert_equal(0, fb.txn { |fbt| fbt.query('(always)').each.to_a }.to_i)
    assert_equal(2, fb.txn { |fbt| fbt.query('(always)').each { |f| f.hello = 33 } }.to_i)
    assert_equal(1, fb.txn { |fbt| fbt.query('(always)').each.to_a[0].zzz = 33 }.to_i)
  end

  def test_tells_inserted_facts_from_modified_ones_in_txn_churn
    fb = Factbase.new
    fb.insert.foo = 1
    inserted = fb.txn { |fbt| fbt.insert.bar = 2 }
    assert_equal([1, 0, 0], [inserted.inserted, inserted.deleted, inserted.added], inserted.to_s)
    modified = fb.txn { |fbt| fbt.query('(eq foo 1)').each { |f| f.baz = 3 } }
    assert_equal([0, 0, 1], [modified.inserted, modified.deleted, modified.added], modified.to_s)
  end

  def test_appends_in_txn
    fb = Factbase.new
    fb.insert.foo = 443
    assert(fb.txn { |fbt| fbt.query('(always)').each { |f| f.hello = 33 } })
  end

  def test_run_txn
    fb = Factbase.new
    fb.txn do |fbt|
      fbt.insert.bar = 42
      fbt.insert.z = 42
    end
    assert_equal(2, fb.size)
    assert_includes(
      assert_raises(StandardError) do
        fb.txn do |fbt|
          fbt.insert.foo = 42
          raise(StandardError, 'intentionally')
        end
      end.message, 'intentionally'
    )
    assert_equal(2, fb.size)
  end

  def test_deals_with_arrays_in_txn
    fb = Factbase.new
    n = fb.insert
    n.foo = 1
    n.foo = 2
    fb.txn do |fbt|
      assert_equal(1, fbt.query('(gt foo 0)').each.to_a.first.foo)
    end
  end

  def test_run_txn_via_query
    fb = Factbase.new
    fb.insert.foo = 1
    assert(
      fb.txn do |fbt|
        fbt.query('(always)').each { |f| f.foo = 42 }
      end
    )
    assert_equal([1, 42], fb.query('(always)').each.to_a[0]['foo'])
  end

  def test_run_txn_with_inv
    fb = Factbase::Inv.new(Factbase.new) { |_p, v| throw('oops') if v == 42 }
    fb.insert.bar = 3
    fb.insert.foo = 5
    assert_equal(2, fb.size)
    assert_includes(
      assert_raises(StandardError) do
        fb.txn do |fbt|
          fbt.insert.foo = 42
        end
      end.message, 'oops'
    )
    assert_equal(2, fb.size)
  end

  def test_all_decorators
    fuzz = Factbase::Fuzz.new
    [
      Factbase::Rules.new(Factbase.new, '(always)'),
      Factbase::Inv.new(Factbase.new) { |_, _| true },
      Factbase::Pre.new(Factbase.new) { |_| true },
      Factbase::Logged.new(Factbase.new, Loog::NULL)
    ].each do |d|
      fuzz.feed(d)
      d.txn do |fbt|
        fuzz.feed(fbt)
      end
      assert_raises(StandardError) do
        d.txn do |fbt|
          fuzz.feed(fbt)
          raise(StandardError, 'oops')
        end
      end
      d.import(d.export)
      assert_equal(4, d.size)
      assert_equal(4, d.query('(always)').each.to_a.size)
    end
  end

  def test_txn_inside_query
    fb = Factbase.new
    fact = fb.insert
    fact.foo = 42
    fact.foo = 555
    fb.query('(exists foo)').each do |f|
      fb.txn do |fbt|
        assert_equal(42, fb.query('(always)').each.to_a.first.foo)
        assert_equal(42, fb.query('(always)').each.to_a.first['foo'].first)
        fbt.insert.bar = 33
      end
      f.xyz = 1
    end
    assert_equal(1, fb.query('(exists xyz)').each.to_a.size)
  end

  def test_evals_complex_txn
    fb = Factbase.new
    n = fb.insert
    n.foo = 42
    n.bar = 555
    fb.txn do |fbt|
      fbt.insert.foo = 333
      fbt.insert.bar = 333
      fbt.query('(eq bar 555)').delete!
      fbt.insert.bar = 555
      fbt.query('(eq bar 777)').delete!
      n1 = fbt.insert
      n1.bar = 9
      n1.bar = 99
    end
    assert_equal(4, fb.query('(always)').each.to_a.size)
  end

  def test_txn_with_rollback
    fb = Factbase.new
    fb.insert.bar = 55
    modified =
      fb.txn do |fbt|
        fbt.insert.bar = 33
        fbt.query('(eq bar 55)').each.to_a.first.boom = 44
        raise(Factbase::Rollback)
      end
    assert_equal('nothing', modified.to_s)
    assert_equal(0, modified.to_i)
    assert_equal(1, fb.query('(always)').each.to_a.size)
    assert_equal(0, fb.query('(exists boom)').each.to_a.size)
  end

  def test_modifies_existing_fact_in_txn
    fb = Factbase.new
    fb.insert.foo = 1
    fb.txn do |fbt|
      fbt.query('(always)').each.to_a.first.bar = 2
    end
    assert_equal(1, fb.query('(eq foo 1)').each.to_a.size)
  end

  def test_reports_no_churn_for_a_fact_inserted_and_deleted_in_txn
    fb = Factbase.new
    fb.insert.a = 1
    churn =
      fb.txn do |fbt|
        fbt.insert.tmp = 1
        fbt.query('(exists tmp)').delete!
      end
    assert_predicate(churn, :zero?, churn.to_s)
    assert_equal(1, fb.size)
  end

  def test_keeps_order_when_modifying_a_fact_in_txn
    fb = Factbase.new
    3.times { |i| fb.insert.then { |f| f.num = i } }
    fb.txn { |fbt| fbt.query('(eq num 0)').each { |f| f.tag = 'x' } }
    assert_equal([0, 1, 2], fb.query('(always)').each.to_a.map(&:num))
    assert_equal(1, fb.query('(exists tag)').each.to_a.size)
  end

  def test_simple_concurrent_inserts
    fb = Factbase.new
    t = Concurrent.processor_count * 20
    Threads.new(t).assert do
      fb.insert
    end
    assert_equal(t, fb.size)
  end

  def test_simple_concurrent_inserts_in_txns
    fb = Factbase.new
    fuzz = Factbase::Fuzz.new
    t = Concurrent.processor_count * 7
    mul = 23
    Threads.new(t).assert do
      assert(
        fb.txn do |fbt|
          fuzz.feed(fbt, mul)
        end
      )
    end
    assert_equal(t * mul, fb.size)
  end

  def test_simple_concurrent_inserts_in_txns_with_sleep
    fb = Factbase.new
    fuzz = Factbase::Fuzz.new
    t = Concurrent.processor_count * 13
    mul = 53
    Threads.new(t).assert do
      assert(
        fb.txn do |fbt|
          sleep(0.01)
          fuzz.feed(fbt, mul)
        end
      )
    end
    assert_equal(t * mul, fb.size)
  end

  def test_concurrent_inserts
    fb = Factbase.new
    t = Concurrent.processor_count * 20
    Threads.new(t).assert do
      fact = fb.insert
      fact.foo = 42
      fact.bar = 49
      fact.value = fact.foo * fact.bar
    end
    assert_equal(t, fb.size)
    assert_equal(t, fb.query('(eq foo 42)').each.to_a.size)
    assert_equal(t, fb.query('(eq bar 49)').each.to_a.size)
    assert_equal(t, fb.query("(eq value #{42 * 49})").each.to_a.size)
  end

  def test_different_values_when_concurrent_inserts
    fb = Factbase.new
    t = Concurrent.processor_count * 16
    Threads.new(t).assert do |i|
      fb.insert.foo = i
    end
    assert_equal(t, fb.size)
    Threads.new(t) do |i|
      f = fb.query("(eq foo #{i})").each.to_a
      assert_equal(1, f.count)
      assert_equal(i, f.first.foo)
    end
  end

  # In this test, we make sure that different properties can be set
  # concurrently without interfering with each other.
  # Pay attention, that we use repetition parameter (r) instead of thread index (_)
  # because one thread may execute multiple jobs.
  def test_different_properties_when_concurrent_inserts
    fb = Factbase.new
    Threads.new(5).assert do |_, r|
      fb.insert.__send__(:"prop_#{r}=", r)
    end
    assert_equal(5, fb.size)
    Threads.new(5).assert do |_, r|
      prop = "prop_#{r}"
      f = fb.query("(eq #{prop} #{r})").each.to_a
      assert_equal(1, f.count)
      assert_equal(r, f.first.__send__(prop.to_sym))
    end
  end

  def test_concurrent_transactions_inserts
    t = Concurrent.processor_count * 19
    fb = Factbase::SyncFactbase.new(Factbase.new)
    Threads.new(t).assert do |i|
      fb.txn do |fbt|
        fbt.insert.thread_id = i
      end
    end
    assert_equal(t, fb.size)
    assert_equal(t, fb.query('(exists thread_id)').each.to_a.size)
  end

  def test_concurrent_transactions_with_rollbacks
    fb = Factbase.new
    fuzz = Factbase::Fuzz.new
    Threads.new.assert do
      fb.txn do |fbt|
        fuzz.feed(fbt)
        raise(Factbase::Rollback)
      end
    end
    assert_equal(0, fb.size)
  end

  def test_concurrent_transactions_successful
    fb = Factbase.new
    t = Concurrent.processor_count * 17
    Threads.new(t).assert do |i|
      fb.txn do |fbt|
        fact = fbt.insert
        fact.thread_id = i
        fact.value = i * 10
      end
    end
    facts = fb.query('(exists thread_id)').each.to_a
    assert_equal(t, facts.size)
    facts.each do |fact|
      assert_equal(fact.value, fact.thread_id * 10)
    end
  end

  # In this test, we make sure that different facts can be initialised
  # concurrently without interfering with each other.
  # Pay attention, that we use repetition parameter (r) instead of thread index (_)
  # because one thread may execute multiple jobs.
  def test_concurrent_queries
    fb = Factbase.new
    Threads.new(2).assert do |_, r|
      fact = fb.insert
      fact.rep = r
      fact.value = r * 10
    end
    Threads.new(2).assert do
      results = fb.query('(exists rep)').each.to_a
      assert_equal(2, results.size)
      assert_equal((0..1).to_a, results.map(&:rep).sort!)
    end
  end

  def test_export_import_concurrent
    fb = Factbase.new
    Threads.new(100).assert do
      fact = fb.insert
      fact.value = 42
    end
    Threads.new(5).assert do
      new_fb = Factbase.new
      new_fb.import(fb.export)
      assert_equal(fb.size, new_fb.size)
      facts = fb.query('(eq value 42)').each.to_a
      assert_equal(100, facts.size)
      facts.each do |fact|
        assert_equal(fact.value, new_fb.query("(eq value #{fact.value})").each.to_a.first.value)
      end
    end
  end

  def test_dup_concurrent
    fb = Factbase.new
    mutex = Mutex.new
    Threads.new(100).assert do
      fb.insert.foo = 42
    end
    fbs = []
    Threads.new(100).assert do
      mutex.synchronize do
        fbs << fb.dup
      end
    end
    assert_equal(100, fbs.size)
    fbs.each do |factbase|
      assert_equal(100, factbase.query('(eq foo 42)').each.to_a.size)
    end
  end

  def test_complains_when_txn_is_left_by_break
    fb = Factbase.new
    assert_raises(RuntimeError) do
      fb.txn do |fbt|
        fbt.insert.foo = 1
        break
      end
    end
  end

  def test_commits_on_exit_by_throw
    fb = Factbase.new
    fb.txn do |fbt|
      fbt.insert.foo = 1
      throw(:commit)
    end
    assert_equal(1, fb.size)
  end

  def test_rolls_back
    fb = Factbase.new
    fb.txn do |fbt|
      fbt.insert.foo = 1
      throw(:rollback)
    end
    assert_equal(0, fb.size)
  end

  def test_get_raise_for_empty_fact
    fb = Factbase.new
    fb.txn do |fbt|
      f = fbt.insert
      f.foo = 123
      f = fbt.query('(always)').each.to_a.first
      assert_equal(123, f.foo)
      assert_equal("Can't find 'bar' attribute out of [foo]", assert_raises(StandardError) { f.bar }.message)
    end
  end

  def test_import_of_corrupt_data
    good = Factbase.new
    good.insert.a = 1
    data = good.export
    ['this is not a factbase', data[0..(data.size / 2)]].each do |bytes|
      assert_includes(
        assert_raises(StandardError) do
          Factbase.new.import(bytes)
        end.message, 'The input is not a valid factbase'
      )
    end
  end

  def test_import_of_a_marshal_with_a_broken_regexp
    ["\x04\b[\x06/\x06[\x00", "\x04\b[\x06/\x06(\x00"].each do |bytes|
      assert_includes(
        assert_raises(StandardError) do
          Factbase.new.import(bytes.b)
        end.message, 'The input is not a valid factbase'
      )
    end
  end

  def test_import_of_a_marshal_with_an_oversized_table
    assert_includes(
      assert_raises(StandardError) do
        Factbase.new.import("\x04\b{\xfc\x00\x00\x00\x40".b)
      end.message, 'The input is not a valid factbase'
    )
  end

  def test_import_rejects_a_valid_marshal_with_the_wrong_shape
    assert_includes(
      assert_raises(StandardError) do
        Factbase.new.import(Marshal.dump({ unexpected: true }))
      end.message,
      'The input is not a valid factbase'
    )
  end

  def test_counts_facts_in_each
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    total = rnd.rand(1..50)
    total.times { fb.insert.foo = rnd.rand(1000) }
    assert_equal(total, fb.each { |m| m }, "each did not return the number of #{total} facts, seed #{seed}")
  end

  def test_counts_no_facts_in_each_of_empty_factbase
    assert_equal(0, Factbase.new.each { |m| m }, 'each of an empty factbase did not return zero')
  end

  def test_counts_facts_in_each_inside_txn
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    total = rnd.rand(1..50)
    total.times { fb.insert.foo = rnd.rand(1000) }
    count = 0
    fb.txn { |fbt| count = fbt.each { |m| m } }
    assert_equal(total, count, "each inside txn did not return the number of #{total} facts, seed #{seed}")
  end

  def test_enumerates_facts_in_each_without_block
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    total = rnd.rand(1..50)
    total.times { fb.insert.foo = rnd.rand(1000) }
    assert_equal(total, fb.each.to_a.size, "each without block lost some of #{total} facts, seed #{seed}")
  end

  def test_transaction_preserves_the_order_and_identity_of_repeated_survivors
    row = { 'id' => [1] }
    middle = { 'id' => [2] }
    maps = [row, middle, row, middle]
    fb = Factbase.new(maps)
    churn = fb.txn { |tx| assert_equal(2, tx.query('(unique id)').delete!) }
    assert_equal(2, churn.deleted)
    assert_equal(0, churn.added)
    assert_equal([row, middle], maps)
    assert_same(row, fb.each.first)
    assert_same(middle, fb.each.to_a.last)
  end

  def test_transaction_counts_both_references_loaded_from_an_export
    row = { 'id' => [1] }
    fb = Factbase.new
    fb.import(Marshal.dump([row, row]))
    assert_equal(2, fb.txn { |tx| tx.query('(always)').delete! }.deleted)
    assert_equal(0, fb.size)
  end

  def test_transaction_preserves_insertions_and_edits_when_a_map_is_repeated
    row = { 'id' => [1] }
    fb = Factbase.new([row, row])
    churn =
      fb.txn do |tx|
        tx.query('(unique id)').delete!
        tx.query('(always)').each.first.value = 7
        tx.insert.id = 3
        fb.insert.id = 2
      end
    assert_equal([1, 1, 1], [churn.inserted, churn.deleted, churn.added])
    assert_equal([1, 2, 3], fb.query('(always)').map(&:id))
    assert_equal([7], fb.each.first['value'])
    refute(row.key?('value'))
  end

  def test_editing_the_first_occurrence_before_deleting_the_second
    row = { 'id' => [1] }
    fb = Factbase.new([row, row])
    churn =
      fb.txn do |tx|
        tx.query('(always)').first.n = 7
        assert_equal([[7], nil], tx.each.map { |map| map.to_h['n'] })
        assert_equal(1, tx.query('(not (unique id))').delete!)
      end
    assert_equal([0, 1, 1], [churn.inserted, churn.deleted, churn.added])
    assert_equal([{ 'id' => [1], 'n' => [7] }], fb.each.to_a)
    refute(row.key?('n'))
  end

  def test_an_indexed_edit_belongs_to_the_survivor_of_a_repeated_row
    require_relative('../lib/factbase/indexed/indexed_factbase')
    ['(eq id 1)', '(exists id)', '(and (eq id 1) (eq flag 2))', '(gt id 0)'].each do |expr|
      row = { 'id' => [1], 'flag' => [2] }
      fb = Factbase::IndexedFactbase.new(Factbase.new([row, row]))
      churn =
        fb.txn do |tx|
          tx.query(expr).first.n = 7
          assert_equal(1, tx.query('(not (unique id))').delete!, expr)
        end
      assert_equal([0, 1, 1], [churn.inserted, churn.deleted, churn.added], expr)
      assert_equal([row.merge('n' => [7])], fb.each.to_a, expr)
      refute(row.key?('n'), expr)
    end
  end

  def test_a_deleted_occurrence_does_not_write_into_a_surviving_alias
    row = { 'id' => [1] }
    fb = Factbase.new([row, row])
    removed = nil
    fb.txn do |tx|
      removed = tx.query('(always)').to_a.last
      tx.query('(not (unique id))').delete!
    end
    removed.n = 7
    assert_equal([{ 'id' => [1] }], fb.each.to_a)
    assert_same(row, fb.each.first)
  end

  def test_edits_of_two_occurrences_are_independent_without_a_deletion
    row = { 'id' => [1] }
    fb = Factbase.new([row, row])
    churn =
      fb.txn do |tx|
        first, second = tx.query('(always)').to_a
        second.n = 2
        first.n = 1
      end
    assert_equal([0, 0, 2], [churn.inserted, churn.deleted, churn.added])
    assert_equal([1, 2], fb.query('(always)').map(&:n))
    refute(row.key?('n'))
  end

  def test_an_earlier_reference_tracks_its_occurrence_after_deletion
    row = { 'id' => [1] }
    fb = Factbase.new([row, row, row])
    fb.txn do |tx|
      middle = tx.query('(always)').to_a[1]
      assert_equal(1, middle.id)
      tx.query('(unique id)').delete!
      middle.n = 3
    end
    assert_equal([{ 'id' => [1], 'n' => [3] }, row], fb.each.to_a)
    assert_same(row, fb.each.to_a.last)
  end

  def test_rollback_retains_both_references_to_one_map
    row = { 'id' => [1] }
    maps = [row, row]
    fb = Factbase.new(maps)
    fb.txn do |tx|
      tx.query('(unique id)').delete!
      throw(:rollback)
    end
    assert_equal(2, maps.size)
    maps.each { |map| assert_same(row, map) }
  end

  def test_counts_facts_left_after_delete_in_each_inside_txn
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    total = rnd.rand(2..50)
    total.times { |i| fb.insert.foo = i }
    count = 0
    fb.txn do |fbt|
      fbt.query("(eq foo #{rnd.rand(total)})").delete!
      count = fbt.each { |m| m }
    end
    assert_equal(total - 1, count, "each inside txn counted a deleted fact among #{total}, seed #{seed}")
  end

  def test_import_is_visible_to_a_query_made_before_it
    other = Factbase.new
    other.insert.foo = 1
    fb = Factbase.new
    q = fb.query('(always)')
    fb.insert.bar = 2
    assert_equal(1, q.each.to_a.size)
    fb.import(other.export)
    assert_equal(2, q.each.to_a.size, 'a query built before import must see the imported facts, as it sees an insert')
    assert_equal(2, fb.size)
  end

  def test_does_not_load_a_file_again_on_insert_and_query
    fb = Factbase.new
    t = fb.to_term('(always)')
    fb.insert
    fb.query(t)
    fb.define_singleton_method(:require_relative) { |f| raise(RuntimeError, "#{f} is loaded again") }
    fb.insert
    assert_equal(2, fb.query(t).each.to_a.size)
  end
end
