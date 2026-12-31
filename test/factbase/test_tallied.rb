# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../test__helper'
require 'threads'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/rules'
require_relative '../../lib/factbase/tallied'
require_relative '../../lib/factbase/term'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestTallied < Factbase::Test
  def test_restores_churn_when_deferred_rules_reject_the_transaction
    base = Factbase.new
    churn = Factbase::Churn.new
    churn.append(2, 3, 4)
    tallied = Factbase::Tallied.new(Factbase::Rules.new(base, '(exists x)'), churn)
    assert_raises(ArgumentError) { tallied.txn { |tx| tx.insert.y = 1 } }
    assert_equal(0, base.size)
    assert_equal('2i/3d/4a', churn.to_s)
    tallied.txn { |tx| tx.insert.x = 1 }
    assert_equal('3i/3d/5a', churn.to_s)
  end

  def test_counts_an_explicitly_committed_transaction
    base = Factbase.new
    tallied = Factbase::Tallied.new(base)
    tallied.txn do |tx|
      tx.insert.x = 1
      throw(:commit)
    end
    assert_equal(1, base.size)
    assert_equal('1i/0d/1a', tallied.churn.to_s)
  end

  def test_counts_size
    assert_equal(0, Factbase::Tallied.new(Factbase.new).size)
  end

  def test_queries_empty_factbase
    assert_equal(0, Factbase::Tallied.new(Factbase.new).query('(gt foo 1)').each.to_a.size)
  end

  def test_rejects_a_missing_churn_before_deleting_rows
    origin = Factbase.new
    origin.insert.status = 'ready'
    origin.insert.status = 'old'
    assert_raises(ArgumentError) do
      Factbase::Tallied.new(origin, nil).query("(eq status 'old')").delete!
    end
    assert_equal(%w[ready old], origin.query('(always)').each.map(&:status))
  end

  def test_rejects_a_counter_without_append_at_construction
    origin = Factbase.new
    origin.insert.status = 'ready'
    error = assert_raises(ArgumentError) { Factbase::Tallied.new(origin, Object.new) }
    assert_includes(error.message, 'churn')
    assert_includes(error.message, 'append')
    assert_equal(1, origin.size)
  end

  def test_accepts_a_separate_recorder_for_direct_changes
    changes = []
    recorder = Object.new
    recorder.define_singleton_method(:append) { |ins, del, add| changes << [ins, del, add] }
    fb = Factbase::Tallied.new(Factbase.new, recorder)
    fb.insert.status = 'ready'
    assert_equal(1, fb.query("(eq status 'ready')").delete!)
    assert_equal([[1, 0, 0], [0, 0, 1], [0, 1, 0]], changes)
    assert_same(recorder, fb.churn)
  end

  def test_counts_simple_changes
    fb = Factbase::Tallied.new(Factbase.new)
    fb.insert.bar = 3
    fb.query('(exists bar)').each do |f|
      f.foo = 42
    end
    assert_equal(1, fb.churn.inserted)
    assert_equal(0, fb.churn.deleted)
    assert_equal(2, fb.churn.added)
  end

  def test_counts_in_one
    fb = Factbase::Tallied.new(Factbase.new)
    fb.insert.bar = 3
    assert_equal(1, fb.query('(agg (eq bar 3) (count))').one)
    assert_equal(1, fb.churn.added)
  end

  def test_dont_count_reads
    fb = Factbase::Tallied.new(Factbase.new)
    fb.insert.x = 1
    facts = fb.query('(always)').each.to_a
    assert_equal(1, facts.size)
    facts.each do |f|
      assert_equal(1, f.x)
      assert_equal([1], f['x'])
    end
    assert_equal(1, fb.query('(agg (always) (nth 0 x))').one.first)
    assert_equal('1i/0d/1a', fb.churn.to_s)
  end

  def test_returns_all_props
    f = Factbase::Tallied.new(Factbase.new).insert
    f.bar = 3
    assert_includes(f.all_properties, 'bar')
  end

  def test_counts_in_txn
    fb = Factbase::Tallied.new(Factbase.new)
    fb.txn do |fbt|
      fbt.insert.boom = 3
      fbt.query('(exists boom)').each do |f|
        f.foo = 88
      end
    end
    assert_equal(1, fb.churn.inserted)
    assert_equal(0, fb.churn.deleted)
    assert_equal(2, fb.churn.added)
  end

  def test_counts_in_txn_after_rollback
    fb = Factbase::Tallied.new(Factbase.new)
    fb.txn do |fbt|
      fbt.insert.boom = 3
      raise(Factbase::Rollback)
    end
    assert_predicate(fb.churn, :zero?)
  end

  def test_counts_in_txn_after_rollback_throw
    fb = Factbase::Tallied.new(Factbase.new)
    fb.txn do |fbt|
      fbt.insert.boom = 3
      throw(:rollback)
    end
    assert_predicate(fb.churn, :zero?)
  end

  def test_keeps_deleted_count_after_rollback
    fb = Factbase::Tallied.new(Factbase.new)
    fb.insert.x = 1
    fb.txn do |fbt|
      fbt.query('(always)').delete!
      raise(Factbase::Rollback)
    end
    assert_equal(1, fb.size, 'the rolled back deletion removed the fact')
    assert_equal(0, fb.churn.deleted, 'the rolled back deletion is counted')
  end

  def test_counts_in_txn_in_threads
    fb = Factbase::Tallied.new(Factbase.new)
    t = 5
    Threads.new(t).assert do |i|
      fb.txn do |fbt|
        fbt.insert.x = i
        fbt.query("(eq x #{i})").each do |f|
          f.__send__(:"a#{i}=", i)
        end
        fbt.query("(lt x #{t + 1})").delete!
      end
    end
    assert_equal(0, fb.size)
    assert_equal(t, fb.churn.inserted)
    assert_equal(t, fb.churn.deleted)
    assert_equal(t * 2, fb.churn.added)
  end

  def test_counts_imported_facts
    src = Factbase.new
    3.times { |i| src.insert.foo = i }
    fb = Factbase::Tallied.new(Factbase.new)
    fb.import(src.export)
    assert_equal(3, fb.size)
    assert_equal(3, fb.churn.inserted, 'Imported facts must be counted as inserted')
  end

  def test_decodes_a_tallied_plain_import_once
    source = Factbase.new
    3.times { |i| source.insert.x = i }
    bytes = source.export
    fb = Factbase::Tallied.new(Factbase.new, Factbase::Churn.new(0, 0, 7))
    loads = 0
    trace = TracePoint.new(:call, :c_call) { |e| loads += 1 if e.self.equal?(Marshal) && e.method_id == :load }
    assert_equal(7, trace.enable(target_thread: Thread.current) { fb.import(bytes) })
    assert_equal(1, loads)
    assert_equal(3, fb.churn.inserted)
    assert_equal([0, 1, 2], fb.query('(exists x)').each.map(&:x))
  end

  def test_counts_only_its_own_import_during_an_interleaved_insert
    maps = []
    origin = Factbase.new(maps)
    writer = Factbase::Tallied.new(origin)
    importer = Factbase::Tallied.new(origin)
    maps.define_singleton_method(:concat) do |batch|
      Thread.new { writer.insert.x = 'other' }.value
      super(batch)
    end
    source = Factbase.new
    2.times { |i| source.insert.x = i }
    importer.import(source.export)
    assert_equal(3, origin.size)
    assert_equal(2, importer.churn.inserted)
    assert_equal(1, writer.churn.inserted)
  end

  def test_validates_before_an_import_that_does_not_forward_the_count
    calls = []
    origin = Factbase.new
    origin.define_singleton_method(:import) do |bytes|
      calls << bytes
      super(bytes, &nil)
    end
    fb = Factbase::Tallied.new(origin)
    assert_raises(StandardError) { fb.import(Marshal.dump('invalid')) }
    assert_empty(calls)
    source = Factbase.new
    source.insert.x = 1
    bytes = source.export
    fb.import(bytes)
    assert_equal([bytes], calls)
    assert_equal(1, fb.size)
    assert_equal(1, fb.churn.inserted)
  end

  def test_keeps_the_counter_when_the_import_cannot_append
    fb = Factbase::Tallied.new(Factbase.new([{}].freeze), Factbase::Churn.new(2, 3, 4))
    source = Factbase.new
    source.insert.x = 1
    assert_raises(FrozenError) { fb.import(source.export) }
    assert_equal(1, fb.size)
    assert_equal('2i/3d/4a', fb.churn.to_s)
  end

  def test_counts_churn_in_one_with_default_context
    n = :_churn_in_one_default
    Factbase::Term.new(:defn, [n, 'fb.insert.value = 2; fb.size']).evaluate(nil, [], Factbase.new)
    begin
      fb = Factbase::Tallied.new(Factbase.new)
      assert_equal(1, fb.query("(#{n})").one)
      assert_equal(1, fb.churn.inserted)
      assert_equal(0, fb.churn.deleted)
      assert_equal(1, fb.churn.added)
      assert_equal(1, fb.size)
    ensure
      Factbase::Term.new(:undef, [n]).evaluate(nil, [], Factbase.new)
    end
  end

  def test_counts_churn_in_one_with_explicit_context
    n = :_churn_in_one_explicit
    Factbase::Term.new(:defn, [n, 'fb.insert.value = 2; fb.size']).evaluate(nil, [], Factbase.new)
    begin
      fb = Factbase::Tallied.new(Factbase.new)
      assert_equal(1, fb.query("(#{n})").one(fb))
      assert_equal(1, fb.churn.inserted)
      assert_equal(0, fb.churn.deleted)
      assert_equal(1, fb.churn.added)
      assert_equal(1, fb.size)
    ensure
      Factbase::Term.new(:undef, [n]).evaluate(nil, [], Factbase.new)
    end
  end

  def test_query_default_context_matches_explicit_context_churn
    n = :_churn_context_match
    Factbase::Term.new(:defn, [n, 'fb.insert.value = 2; fb.size']).evaluate(nil, [], Factbase.new)
    begin
      fb1 = Factbase::Tallied.new(Factbase.new)
      fb2 = Factbase::Tallied.new(Factbase.new)
      assert_equal(fb2.query("(#{n})").one(fb2), fb1.query("(#{n})").one)
      assert_equal(fb2.churn.inserted, fb1.churn.inserted)
      assert_equal(fb2.churn.deleted, fb1.churn.deleted)
      assert_equal(fb2.churn.added, fb1.churn.added)
      assert_equal(fb2.size, fb1.size)
    ensure
      Factbase::Term.new(:undef, [n]).evaluate(nil, [], Factbase.new)
    end
  end

  def test_dont_count_insertion_that_raises
    churn = Factbase::Churn.new
    fb = Factbase::Tallied.new(Factbase.new([].freeze), churn)
    begin
      fb.insert
    rescue FrozenError
      nil
    end
    assert_predicate(churn, :zero?, "churn counts an insertion that never happened: #{churn}")
  end

  def test_keeps_previous_churn_when_insertion_raises
    seed = Random.new_seed
    random = Random.new(seed)
    churn = Factbase::Churn.new(random.rand(1..1000), random.rand(1..1000), random.rand(1..1000))
    before = churn.to_s
    fb = Factbase::Tallied.new(Factbase.new([{ 'x' => [1] }].freeze), churn)
    begin
      fb.insert
    rescue FrozenError
      nil
    end
    assert_equal(before, churn.to_s, "failed insertion changed the churn of #{before}, seed #{seed}")
  end
end
