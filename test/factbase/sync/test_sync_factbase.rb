# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'threads'
require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/sync/sync_factbase'
require_relative '../../test__helper'

# Sync factbase test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSyncFactbase < Factbase::Test
  def test_preserves_the_decorator_inside_a_transaction
    fb = Factbase::SyncFactbase.new(Factbase.new)
    fb.txn do |txn|
      assert_instance_of(Factbase::SyncFactbase, txn)
      txn.insert.x = 42
      assert_equal([42], txn.query('(always)').map(&:x))
    end
    assert_equal([42], fb.query('(always)').map(&:x))
  end

  def test_clearing_an_import_result_preserves_the_rows
    fb = Factbase::SyncFactbase.new(Factbase.new)
    fb.insert.foo = 1
    source = Factbase.new
    source.insert.foo = 2
    result = fb.import(source.export)
    assert_equal([{ 'foo' => [1] }, { 'foo' => [2] }], result)
    result.clear
    assert_equal(2, fb.size)
    assert_equal([1, 2], fb.query('(always)').map(&:foo))
  end

  def test_an_import_result_does_not_grow_later
    fb = Factbase::SyncFactbase.new(Factbase.new)
    source = Factbase.new
    source.insert.foo = 1
    result = fb.import(source.export)
    assert_equal(1, result.size)
    fb.insert.foo = 2
    assert_equal([{ 'foo' => [1] }], result)
    assert_equal(2, fb.size)
  end

  def test_keeps_a_non_array_import_result
    origin = Object.new
    marker = Object.new
    origin.define_singleton_method(:import) { |_bytes| marker }
    assert_same(marker, Factbase::SyncFactbase.new(origin).import(Factbase.new.export))
  end

  def test_queries_and_inserts
    fb = Factbase::SyncFactbase.new(Factbase.new)
    fb.insert.foo = 42
    assert_equal(1, fb.query('(exists foo)').each { fb.insert })
    assert_equal(2, fb.size)
  end

  def test_insert_threadsafe
    fb = Factbase::SyncFactbase.new(Factbase.new)
    Threads.new(10).assert do
      sleep(rand(0.01..0.20))
      fb.insert.then do |f|
        f.foo = 42
      end
    end
    assert_equal(10, fb.query('(exists foo)').each.to_a.size)
  end

  def test_nested_query_each_and_insert_threadsafe
    fb = Factbase::SyncFactbase.new(Factbase.new)
    fb.insert.baz = 43
    count = 0
    Threads.new(10).assert do
      fb.insert.bar = 42
      sleep(rand(0.01..0.10))
      fb.txn do |fbt|
        fbt.query('(exists baz)').each do |_f|
          sleep(rand(0.01..0.10))
          count += 1
          fbt.insert.foo = 42
        end
      end
    end
    assert_equal(1, fb.query('(exists baz)').each.to_a.size)
    assert_equal(10, fb.query('(exists foo)').each.to_a.size)
    assert_equal(10, fb.query('(exists bar)').each.to_a.size)
    assert_equal(10, count)
  end

  def test_change_property_value_in_txn_threadsafe
    fb = Factbase::SyncFactbase.new(Factbase.new)
    fb.insert.baz = 42
    t = 100
    Threads.new(t).assert do
      fb.insert.bar = 42
      sleep(rand(0.001..0.01))
      fb.txn do |fbt|
        fbt.query('(exists baz)').each do |f|
          sleep(rand(0.001..0.01))
          f.foo = 42
          fbt.insert.foo = 42
        end
      end
    end
    assert_equal(
      t + 1, fb.query('(exists foo)').each.to_a.size,
      'Number of facts with the foo property, must be equal to the number of threads that insert a new fact ' \
      'with the foo property + one modifying fact with baz property'
    )
    assert_equal(t, fb.query('(exists bar)').each.to_a.size)
    fb.query('(exists baz)').each.to_a.then do |fs|
      assert_equal(1, fs.size)
      assert_equal(t, fs.first['foo'].size)
    end
  end

  def test_reads_directly_under_the_monitor
    monitor = Monitor.new
    fb = Factbase::SyncFactbase.new(Factbase.new, monitor)
    fb.insert.x = 1
    [-> { fb.each { |_m| true } }, -> { fb.size }, -> { fb.export }].each do |read|
      monitor.synchronize do
        t = Thread.new { read.call }
        sleep(0.05)
        assert_predicate(t, :alive?, 'a direct read went around the monitor')
        t.kill
      end
    end
    assert_equal(1, fb.each { |_m| true })
  end

  def test_refuses_a_nil_factbase
    assert_raises(ArgumentError) { Factbase::SyncFactbase.new(nil) }
  end
end
