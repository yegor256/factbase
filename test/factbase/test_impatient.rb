# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'benchmark'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/impatient'
require_relative '../../lib/factbase/query'

require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestImpatient < Factbase::Test
  def test_preserves_the_decorator_inside_a_transaction
    fb = Factbase::Impatient.new(Factbase.new)
    fb.txn do |txn|
      assert_instance_of(Factbase::Impatient, txn)
      txn.insert.x = 42
      assert_equal([42], txn.query('(always)').map(&:x))
    end
    assert_equal([42], fb.query('(always)').map(&:x))
  end

  class SlowFactbase < Factbase
    class SlowQuery < Factbase::Query
      def one(fb = @fb, params = {})
        sleep(0.2)
        super
      end
    end

    def query(term, maps = nil)
      maps ||= @maps
      term = to_term(term) if term.is_a?(String)
      SlowQuery.new(maps, term, self)
    end
  end

  class SlowDeleteFactbase < Factbase
    class SlowQuery < Factbase::Query
      def delete!(fb = @fb)
        sleep(0.2)
        super
      end
    end

    def query(term, maps = nil)
      maps ||= @maps
      term = to_term(term) if term.is_a?(String)
      SlowQuery.new(maps, term, self)
    end
  end

  class SlowStepsFactbase < Factbase
    class SlowQuery < Factbase::Query
      def each(fb = @fb, params = {})
        return to_enum(__method__, fb, params) unless block_given?
        super do |f|
          sleep(0.03)
          yield(f)
        end
      end
    end

    def query(term, maps = nil)
      maps ||= @maps
      term = to_term(term) if term.is_a?(String)
      SlowQuery.new(maps, term, self)
    end
  end

  class SlowEnoughFactbase < Factbase
    class SlowQuery < Factbase::Query
      def one(fb = @fb, params = {})
        sleep(1.5)
        super
      end
    end

    def query(term, maps = nil)
      maps ||= @maps
      term = to_term(term) if term.is_a?(String)
      SlowQuery.new(maps, term, self)
    end
  end

  class DeadlockFactbase < Factbase
    class DeadlockQuery < Factbase::Query
      def each(fb = @fb, params = {})
        return to_enum(__method__, fb, params) unless block_given?
        i = 0
        super do |f|
          i += 1
          if @fb.raise_on == i && @fb.fired.nil?
            @fb.fired = true
            raise(ThreadError, @fb.message)
          end
          yield(f)
        end
      end
    end

    attr_accessor :message, :raise_on, :fired

    def initialize(maps = [])
      super
      @message = 'deadlock; lock already owned by another fiber belonging to the same thread'
      @raise_on = 1
    end

    def query(term, maps = nil)
      maps ||= @maps
      term = to_term(term) if term.is_a?(String)
      DeadlockQuery.new(maps, term, self)
    end
  end

  def test_simple_query
    fb = Factbase::Impatient.new(Factbase.new)
    fb.insert
    fb.insert.bar = 3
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

  def test_query_one
    fb = Factbase::Impatient.new(Factbase.new)
    fb.insert
    fb.insert.bar = 42
    assert_equal(1, fb.query('(agg (exists bar) (count))').one)
    assert_equal([42], fb.query('(agg (exists bar) (first bar))').one)
  end

  def test_query_one_timeout
    slow = SlowFactbase.new
    10_000.times do
      slow.insert.value = rand(1000)
    end
    fb = Factbase::Impatient.new(slow, timeout: 0.01)
    assert_includes(
      assert_raises(StandardError) do
        fb.query('(agg (min value))').one
      end.message, 'timed out after'
    )
  end

  def test_delete_timeout
    slow = SlowDeleteFactbase.new
    1000.times do |i|
      slow.insert.value = i
    end
    fb = Factbase::Impatient.new(slow, timeout: 0.01)
    assert_includes(
      assert_raises(StandardError) do
        fb.query('(gt value 500)').delete!
      end.message, 'timed out after'
    )
  end

  def test_with_txn
    fb = Factbase::Impatient.new(Factbase.new)
    assert(
      fb.txn do |fbt|
        fbt.insert.foo = 42
      end
    )
    assert_equal(1, fb.size)
  end

  def test_each_inside_txn_over_sync_factbase
    require_relative('../../lib/factbase/sync/sync_factbase')
    fb = Factbase::Impatient.new(Factbase::SyncFactbase.new(Factbase.new))
    fb.insert.foo = 42
    assert_equal(1, fb.query('(always)').each.to_a.size)
    fb.txn do |fbt|
      assert_equal(1, fbt.query('(always)').each.to_a.size)
    end
    counted = 0
    fb.txn do |fbt|
      fbt.query('(always)').each { counted += 1 }
    end
    assert_equal(1, counted, 'each with a block must work inside txn over a synchronized factbase')
  end

  def test_returns_int
    fb = Factbase.new
    fb.insert
    fb.insert
    assert_equal(2, Factbase::Impatient.new(fb).query('(always)').each(&:to_s))
  end

  def test_returns_int_when_empty
    assert_equal(0, Factbase::Impatient.new(Factbase.new).query('(always)').each(&:to_s))
  end

  def test_returns_to_s_correctly
    q = '(always)'
    assert_equal(q, Factbase.new.query(q).to_s)
  end

  def test_enumerator_support
    fb = Factbase::Impatient.new(Factbase.new)
    assert_equal(0, fb.query('(always)').each.to_a.size)
    fb.insert
    assert_equal(1, fb.query('(always)').each.to_a.size)
  end

  def test_query_completes_before_timeout
    fb = Factbase::Impatient.new(Factbase.new, timeout: 1)
    100.times do |i|
      fb.insert.index = i
    end
    count = 0
    fb.query('(always)').each do |f|
      count += 1
      assert_equal(count - 1, f.index)
    end
    assert_equal(100, count)
  end

  def test_each_stops_when_the_caller_breaks
    fb = Factbase::Impatient.new(Factbase.new, timeout: 5)
    [1, 2, 3, 0, 4].each { |v| fb.insert.foo = v }
    seen = []
    fb.query('(and (gt foo -100) (eq (div 6 foo) (div 6 foo)))').each do |f|
      seen << f.foo
      break if seen.size == 2
    end
    assert_equal([1, 2], seen)
  end

  def test_each_does_not_time_out_consumer
    fb = Factbase::Impatient.new(Factbase.new, timeout: 0.01)
    fb.insert
    assert_equal(1, fb.query('(always)').each { sleep(0.02) })
  end

  def test_spends_the_budget_even_when_the_wall_clock_goes_back
    slow = SlowStepsFactbase.new
    5.times { slow.insert.x = 1 }
    fb = Factbase::Impatient.new(slow, timeout: 0.05)
    shift = 0
    Time.singleton_class.alias_method(:real_now, :now)
    Time.define_singleton_method(:now) { real_now - (shift += 100) }
    begin
      assert_match(/timed out|out of time/, assert_raises(StandardError) { fb.query('(always)').each.to_a }.message)
    ensure
      Time.singleton_class.alias_method(:now, :real_now)
      Time.singleton_class.remove_method(:real_now)
    end
  end

  def test_custom_timeout
    slow = SlowEnoughFactbase.new
    slow.insert.value = 42
    assert_operator(
      Benchmark.realtime do
        assert_equal([42], Factbase::Impatient.new(slow, timeout: 2).query('(agg (eq value 42) (first value))').one)
      end, :>=, 1.5
    )
  end

  def test_refuses_an_infinite_timeout
    assert_includes(
      assert_raises(ArgumentError) { Factbase::Impatient.new(Factbase.new, timeout: Float::INFINITY) }.message,
      'must be finite'
    )
  end

  def test_nil_factbase_raises
    assert_equal(
      'The "fb" is nil',
      assert_raises(StandardError) do
        Factbase::Impatient.new(nil)
      end.message
    )
  end

  def test_lets_stop_iteration_from_the_block_through
    fb = Factbase::Impatient.new(Factbase.new)
    3.times { fb.insert.x = 1 }
    seen = 0
    assert_raises(StopIteration) do
      fb.query('(always)').each do |_f|
        seen += 1
        raise(StopIteration) if seen == 2
      end
    end
    assert_equal(2, seen)
  end

  def test_rethrows_unrelated_thread_error_from_first_pull
    fb = Factbase::Impatient.new(DeadlockFactbase.new)
    fb.insert.x = 1
    fb.message = 'unknown lock failure'
    counted = 0
    assert_raises(ThreadError) do
      fb.query('(always)').each { counted += 1 }
    end
    assert_equal(0, counted, 'an unrelated ThreadError from the first pull must propagate')
  end

  def test_rethrows_thread_error_after_a_successful_yield
    fb = Factbase::Impatient.new(DeadlockFactbase.new)
    fb.insert.x = 1
    fb.insert.x = 2
    fb.raise_on = 2
    counted = 0
    assert_raises(ThreadError) do
      fb.query('(always)').each { counted += 1 }
    end
    assert_equal(
      1, counted,
      'a deadlock-looking ThreadError after a successful yield must propagate, not re-materialize'
    )
  end

  def test_lets_stop_iteration_from_the_block_through_txn_over_sync_factbase
    require_relative('../../lib/factbase/sync/sync_factbase')
    fb = Factbase::Impatient.new(Factbase::SyncFactbase.new(Factbase.new))
    3.times { fb.insert.x = 1 }
    seen = 0
    fb.txn do |fbt|
      assert_raises(StopIteration) do
        fbt.query('(always)').each do |_f|
          seen += 1
          raise(StopIteration) if seen == 2
        end
      end
    end
    assert_equal(2, seen, 'each inside txn over a sync factbase must let StopIteration from the block through')
  end
end
