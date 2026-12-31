# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase/lazy_taped'
require_relative '../../lib/factbase/lazy_taped_array'
require_relative '../../lib/factbase/lazy_taped_hash'

require_relative '../test__helper'

# Test for Factbase::LazyTaped::LazyTapedHash.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Author:: Philip Belousov (belousovfilip@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestLazyTapedHash < Factbase::Test
  def test_commits_partial_mutations_after_handled_callback_errors
    %i[transform_values! merge!].each do |operation|
      base = Factbase.new
      fact = base.insert
      fact.x = 1
      fact.y = 2
      churn =
        base.txn do |tx|
          tx.each do |map|
            assert_raises(RuntimeError) do
              if operation == :transform_values!
                map.transform_values! do |values|
                  raise(RuntimeError, 'stop') if values == [2]
                  [3]
                end
              else
                map.merge!('x' => [3], 'y' => [4]) do |key, _old, value|
                  raise(RuntimeError, 'stop') if key == 'y'
                  value
                end
              end
            end
            assert_equal([3], map['x'].to_a)
          end
        end
      assert_equal(3, base.query('(always)').first.x)
      assert_equal(2, base.query('(always)').first.y)
      assert_equal(1, churn.added)
      assert_equal(0, churn.deleted)
    end
  end

  def test_does_not_journal_a_failed_copy
    added = []
    hash = Factbase::LazyTaped::LazyTapedHash.new(
      { 'x' => [1] },
      Class.new(Factbase::LazyTaped) do
        def get_copied_map(_origin)
          raise(RuntimeError, 'copy failed')
        end
      end.new([]),
      added
    )
    assert_equal('copy failed', assert_raises(RuntimeError) { hash.clear }.message)
    assert_empty(added)
    refute_predicate(hash, :copied?)
  end

  def test_does_not_journal_a_failed_mutator_without_changes
    hash, origin, added = wrap({ 'x' => [1] })
    assert_raises(TypeError) { hash.merge!(nil) }
    assert_empty(added)
    assert_equal(origin, hash.to_h)
  end

  def test_journals_array_changes_before_a_callback_raises
    hash, _origin, added = wrap({ 'x' => [1] })
    assert_raises(RuntimeError) do
      hash.transform_values! do |values|
        values << 2
        raise(RuntimeError, 'stop')
      end
    end
    assert_equal([1, 2], hash['x'].to_a)
    assert_includes(added, hash.tracking_id)
  end

  def test_keys
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    assert_read(hash, origin, %w[foo bar], hash.keys)
  end

  def test_map
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    assert_read(hash, origin, %w[bar=[2] foo=1], hash.map { |k, v| "#{k}=#{v}" }.sort!)
  end

  def test_deferred_map_cannot_write_through_a_read
    fb = Factbase.new([{ 'nums' => [1, 2] }])
    result =
      fb.txn do |tx|
        pairs = tx.each.first.map
        assert_kind_of(Enumerator, pairs)
        assert_equal([['nums', [1, 2, 3]]], pairs.each { |key, list| [key, list << 3] })
        assert_equal([['nums', [1, 2]]], pairs.to_a)
      end
    assert_equal(0, result.added)
    assert_equal(0, result.deleted)
    assert_equal(0, result.inserted)
    assert_equal([{ 'nums' => [1, 2] }], fb.each.to_a)
  end

  def test_deferred_map_sees_a_later_transaction_write
    fb = Factbase.new([{ 'nums' => [1, 2] }])
    result =
      fb.txn do |tx|
        row = tx.each.first
        pairs = row.map
        row['nums'] << 3
        assert_equal([['nums', [1, 2, 3]]], pairs.to_a)
        pairs.each { |key, list| list.clear if key == 'nums' }
        assert_equal([{ 'nums' => [1, 2] }], fb.each.to_a)
        assert_equal([1, 2, 3], row['nums'].to_a)
      end
    assert_equal(1, result.added)
    assert_equal(0, result.inserted)
    assert_equal(0, result.deleted)
    assert_equal([{ 'nums' => [1, 2, 3] }], fb.each.to_a)
  end

  def test_reed_scalar
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    assert_kind_of(Integer, hash['foo'])
    assert_read(hash, origin, 1, hash['foo'])
  end

  def test_reed_array
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    assert_kind_of(Factbase::LazyTaped::LazyTapedArray, hash['bar'])
    assert_read(hash, origin, [2], hash['bar'].to_a)
  end

  def test_write_scalar
    hash, origin, added = wrap({ 'foo' => 1, 'bar' => [2] })
    hash['baz'] = 4
    assert_write(hash, origin, added, 4, hash['baz'])
  end

  def test_write_array
    hash, origin, added = wrap({ 'foo' => 1, 'bar' => [2] })
    hash['baz'] = [4]
    assert_write(hash, origin, added, 4, hash['baz'][0])
  end

  def test_ensure_copied_after_ensure_copied_map
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    hash.ensure_copied_map
    assert_copied(hash, origin)
  end

  def test_ensure_copied_after_get_copied_array
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    hash.get_copied_array('foo')
    assert_copied(hash, origin)
  end

  def test_tracking_id
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    assert_equal(origin.object_id, hash.tracking_id)
    hash.ensure_copied_map
    refute_equal(origin.object_id, hash.tracking_id)
  end

  def test_copying_state
    hash, origin = wrap({ 'foo' => 1, 'bar' => [2] })
    refute_copied(hash, origin)
    hash.ensure_copied_map
    assert_copied(hash, origin)
  end

  def test_delegates_size
    hash, origin, = wrap({ 'a' => 1, 'b' => 2 })
    assert_read(hash, origin, 2, hash.size)
  end

  def test_method_missing_bang_triggers_copy
    hash, origin = wrap({ 'a' => 1, 'b' => nil, 'c' => 3 })
    hash.compact!
    assert_copied(hash, origin)
    assert_equal({ 'a' => 1, 'b' => nil, 'c' => 3 }, origin, 'Original should not be modified')
  end

  def test_non_bang_mutators_trigger_copy
    mutations = [
      [:delete, ['a'], nil, { 'b' => 2 }],
      [:store, ['c', 3], nil, { 'a' => 1, 'b' => 2, 'c' => 3 }],
      [:clear, [], nil, {}],
      [:update, [{ 'c' => 3 }], nil, { 'a' => 1, 'b' => 2, 'c' => 3 }],
      [:delete_if, [], 'a', { 'b' => 2 }],
      [:keep_if, [], 'b', { 'b' => 2 }]
    ]
    mutations.each do |method, arguments, key, expected|
      hash, origin, added = wrap({ 'a' => 1, 'b' => 2 })
      hash.public_send(method, *arguments) { |candidate, _value| candidate == key }
      assert_copied(hash, origin)
      assert_equal(expected, hash.to_h)
      assert_equal({ 'a' => 1, 'b' => 2 }, origin, 'Original should not be modified')
      refute_empty(added, 'Modified map should be tracked')
    end
  end

  def test_method_missing_reader_does_not_copy
    hash, origin = wrap({ 'a' => 1, 'b' => 2 })
    assert_read(hash, origin, 2, hash.size)
  end

  def test_reads_what_another_handle_wrote
    taped = Factbase::LazyTaped.new([{ 'id' => [1] }])
    handles = Array.new(2) { taped.each.first }
    handles.first['seen'] = [1]
    assert_equal([1], handles.last['seen'].to_a)
  end

  def test_does_not_expose_the_original_arrays
    %i[values map to_h to_h_with_block].each do |name|
      fb = Factbase.new
      fb.insert.x = 1
      fb.txn do |transaction|
        read_array(transaction.each.first, name) << 2
        raise(Factbase::Rollback)
      end
      assert_equal({ 'x' => [1] }, fb.each.first.to_h, name)
    end
  end

  private

  def read_array(hash, name)
    case name
    when :values then hash.values.first
    when :map then hash.map { |_key, items| items }.first
    when :to_h_with_block then hash.to_h { |key, items| [key, items] }['x']
    else hash.to_h['x']
    end
  end

  def wrap(input)
    added = []
    origin = [{ 'foo' => 1 }, input, { 'baz' => [3] }]
    [Factbase::LazyTaped::LazyTapedHash.new(origin[1], Factbase::LazyTaped.new(origin), added), origin[1], added]
  end

  def assert_copied(hash, origin)
    refute_equal(origin.object_id, hash.tracking_id)
    assert_predicate(hash, :copied?)
  end

  def refute_copied(hash, origin)
    assert_equal(origin.object_id, hash.tracking_id)
    refute_predicate(hash, :copied?)
  end

  def assert_read(hash, origin, expected, actual)
    assert_equal(expected, actual)
    refute_copied(hash, origin)
  end

  def assert_write(hash, origin, added, expected, actual)
    assert_equal(expected, actual)
    refute_empty(added)
    assert_copied(hash, origin)
  end
end
