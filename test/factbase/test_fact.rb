# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'date'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/fact'

require_relative '../test__helper'

# Fact test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestFact < Factbase::Test
  def test_refuses_a_float_that_is_not_a_number
    f = Factbase::Fact.new({})
    [Float::NAN, Float::INFINITY, -Float::INFINITY].each do |v|
      assert_raises(StandardError) { f.value = v }
    end
  end

  def test_refuses_values_of_unsupported_types
    f = Factbase::Fact.new({})
    [:foo, [1], { 'a' => 1 }, Date.new(2024, 1, 1)].each do |v|
      assert_includes(
        assert_raises(ArgumentError, v.inspect) { f.value = v }.message,
        "The type '#{v.class}' of 'value' is not allowed"
      )
    end
    assert_empty(f.all_properties, 'a value of unsupported type is stored in the fact')
  end

  def test_reads_single_values_as_whole_properties_from_json_rows
    fb = Factbase.new(JSON.parse('[{"where":"github","hours":42,"closed":false}]'))
    row = fb.query('(eq hours 42)').first
    assert_equal(42, fb.query('(sum hours)').one)
    assert_equal(42, row.hours)
    assert_equal('github', row.where)
    assert_predicate(row['where'].first, :frozen?)
    refute(row.closed)
  end

  def test_appends_to_individual_values_without_changing_the_original_text
    source = +'github'
    fb = Factbase.new([{ 'where' => source, 'hours' => 42, 'closed' => false }])
    row = fb.query('(always)').first
    row.where = 'gitlab'
    row.hours = 8
    row.closed = true
    saved = fb.query('(always)').first
    assert_equal('github', source)
    assert_equal(%w[github gitlab], saved['where'])
    assert_equal([42, 8], saved['hours'])
    assert_equal([false, true], saved['closed'])
  end

  def test_injects_data_correctly
    map = {}
    f = Factbase::Fact.new(map)
    f.foo_bar = 1
    f.bar = 2
    f.bar = 3
    assert_equal(2, map.size)
    assert_equal([1], map['foo_bar'])
    assert_equal([2, 3], map['bar'])
  end

  def test_simple_resetting
    f = Factbase::Fact.new({})
    f.foo = 42
    assert_equal(42, f.foo, f.to_s)
    f.foo = 256
    assert_equal(42, f.foo, f.to_s)
    assert_equal([42, 256], f['foo'], f.to_s)
  end

  def test_keeps_repeated_values_in_insertion_order
    map = {}
    f = Factbase::Fact.new(map)
    f.foo = 42
    f.foo = 'Hello'
    assert_equal(2, map['foo'].size)
    f.foo = 42
    assert_equal([42, 'Hello', 42], f['foo'])
  end

  def test_fails_when_empty
    f = Factbase::Fact.new({})
    assert_raises(StandardError) do
      f.something
    end
  end

  def test_fails_when_setting_nil
    f = Factbase::Fact.new({})
    assert_raises(StandardError) do
      f.foo = nil
    end
  end

  def test_fails_when_setting_empty
    f = Factbase::Fact.new({})
    assert_raises(StandardError) do
      f.foo = ''
    end
  end

  def test_fails_when_not_found
    f = Factbase::Fact.new({})
    f.first = 42
    assert_raises(StandardError) do
      f.second
    end
  end

  def test_set_by_name
    f = Factbase::Fact.new({})
    f.__send__(:_foo_bar=, 42)
    assert_equal(42, f._foo_bar, f.to_s)
  end

  def test_set_twice_same_value
    map = {}
    f = Factbase::Fact.new(map)
    f.foo = 42
    f.foo = 42
    assert_equal([42, 42], map['foo'])
  end

  def test_time_in_utc
    f = Factbase::Fact.new({})
    t = Time.now
    f.foo = t
    assert_equal(t.utc, f.foo)
    assert_equal(t.utc.to_s, f.foo.to_s)
  end

  def test_keeps_the_given_time_untouched
    f = Factbase::Fact.new({})
    t = Time.new(2024, 1, 1, 12, 0, 0, '+03:00').freeze
    f.foo = t
    assert_equal(10_800, t.utc_offset)
    assert_predicate(f.foo, :utc?)
    assert_equal(t, f.foo)
  end

  def test_some_names_are_prohibited
    f = Factbase::Fact.new({})
    assert_raises(StandardError) { f.to_s = 42 }
    assert_raises(StandardError) { f.class = 42 }
  end

  def test_refuses_names_read_as_booleans
    f = Factbase::Fact.new({})
    %w[true false].each do |n|
      assert_includes(assert_raises(StandardError, n) { f.__send__(:"#{n}=", 1) }.message, 'read as a boolean')
    end
  end

  def test_get_all_properties
    f = Factbase::Fact.new({})
    f.foo = 42
    assert_includes(f.all_properties, 'foo')
  end

  def test_stores_booleans
    fb = Factbase.new
    f = fb.insert
    f.yes = true
    f.no = false
    assert_equal([true], f['yes'])
    assert_equal([false], f['no'])
    fresh = Factbase.new
    fresh.import(fb.export)
    assert_equal([true], fresh.query('(exists yes)').each.to_a.first['yes'])
  end

  def test_keeps_value_when_caller_changes_string
    seed = Random.new_seed
    rnd = Random.new(seed)
    text = Array.new(rnd.rand(1..64)) { rnd.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    s = text.dup
    f = Factbase::Fact.new({})
    f.foo = s
    s << rnd.rand(0x3b1..0x3c9).chr(Encoding::UTF_8)
    assert_equal(text, f.foo, "fact follows the change of the given string, seed #{seed}")
  end

  def test_cannot_change_string_read_from_fact
    seed = Random.new_seed
    rnd = Random.new(seed)
    f = Factbase::Fact.new({})
    f.foo = Array.new(rnd.rand(1..64)) { rnd.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    assert_raises(FrozenError, "string read from fact can be changed in place, seed #{seed}") do
      f.foo << 'Q'
    end
  end

  def test_does_not_expose_mutable_imported_strings
    fb = Factbase.new
    fb.import(Marshal.dump([{ 'foo' => [+'bar'] }]))
    assert_raises(FrozenError) { fb.query('(always)').first.foo << 'baz' }
    assert_raises(FrozenError) do
      fb.txn do |tx|
        tx.query('(always)').each { |fact| fact['foo'][0] << 'baz' }
      end
    end
    assert_equal('bar', fb.query('(always)').first.foo)
  end

  def test_keeps_shared_imported_string_frozen_through_brackets
    src = Factbase.new
    src.insert.kind = 'book'
    src.insert.kind = 'book'
    fb = Factbase.new
    fb.import(src.export)
    assert_raises(FrozenError) { fb.query('(always)').each.to_a.first['kind'][0] << '-draft' }
    assert_equal(%w[book book], fb.query('(always)').each.map(&:kind))
    assert_equal(2, fb.query("(eq kind 'book')").each.to_a.size)
  end

  def test_keeps_other_values_of_imported_fact_as_they_are_through_brackets
    fb = Factbase.new
    fb.import(Marshal.dump([{ 'foo' => [+'bar', 42, 1.5] }]))
    vv = fb.query('(always)').first['foo']
    assert_equal(['bar', 42, 1.5], vv)
    assert_predicate(vv[0], :frozen?)
  end

  def test_keeps_value_of_string_changed_in_rolled_back_txn
    seed = Random.new_seed
    rnd = Random.new(seed)
    text = Array.new(rnd.rand(1..64)) { rnd.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    s = text.dup
    fb = Factbase.new
    fb.insert.foo = s
    fb.txn do
      s << 'Q'
      raise(Factbase::Rollback)
    end
    assert_equal([text], fb.query('(always)').each.map(&:foo), "rolled back change survived, seed #{seed}")
  end

  def test_cannot_change_string_of_fact_found_by_query
    seed = Random.new_seed
    rnd = Random.new(seed)
    fb = Factbase.new
    fb.insert.foo = Array.new(rnd.rand(1..64)) { rnd.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    assert_raises(FrozenError, "string of fact found by query can be changed in place, seed #{seed}") do
      fb.query('(always)').each { |f| f.foo << 'Q' }
    end
  end

  def test_keeps_its_values_when_the_caller_changes_what_it_read
    f = Factbase::Fact.new({})
    f.foo = 42
    f['foo'].clear
    f['foo'] << 'boom'
    assert_equal([42], f['foo'])
    assert_equal(42, f.foo)
  end

  def test_prints_properties_sorted_by_name
    f = Factbase::Fact.new({})
    f.zeta = 'Жора'
    f.alpha = 42
    assert_equal('[ alpha: [42], zeta: ["Жора"] ]', f.to_s, 'printed fact is not sorted by property name')
  end
end
