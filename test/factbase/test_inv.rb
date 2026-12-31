# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../test__helper'
require 'loog'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/inv'
require_relative '../../lib/factbase/pre'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestInv < Factbase::Test
  def test_checks_map_edits_at_commit
    fb =
      Factbase::Inv.new(Factbase.new) do |name, value|
        raise(ArgumentError, 'negative units') if name == 'units' && value.negative?
      end
    fb.insert.units = 4
    assert_raises(ArgumentError) do
      fb.txn do |tx|
        tx.each.first['units'] << -1
        tx.insert.units = 8
      end
    end
    assert_equal([{ 'units' => [4] }], fb.each.to_a)
    assert_raises(ArgumentError) do
      fb.txn do |tx|
        tx.each { |row| row['units'] = [5, -2] }
        throw(:commit)
      end
    end
    assert_raises(ArgumentError) do
      fb.txn do |tx|
        tx.insert.units = 10
        tx.each.to_a.last['units'] << -5
      end
    end
    assert_equal([4], fb.query('(always)').first['units'])
  end

  def test_checks_a_duplicate_appended_to_a_new_map
    seen = []
    fb = Factbase::Inv.new(Factbase.new) { |_name, value| seen << value }
    fb.insert.units = 1
    fb.txn do |tx|
      tx.each.first
      tx.insert.units = 8
      tx.each.to_a.last['units'] << 8
    end
    assert_equal([1, 8, 8], seen)
  end

  def test_checks_only_new_unverified_values_on_surviving_maps
    seen = []
    fb = Factbase::Inv.new(Factbase.new) { |name, value| seen << [name, value] }
    fb.insert.units = 4
    fb.insert.units = 5
    seen.clear
    fb.txn do |tx|
      changed, removed = tx.each.to_a
      removed['units'] << 8
      tx.query('(eq units 5)').delete!
      tx.query('(always)').first.units = 7
      tx.each.first['units'] << 4
      changed['units'] << 6
    end
    assert_equal([['units', 7], ['units', 4], ['units', 6]], seen)
    fb.txn do |tx|
      tx.each.first['units'] << 9
      throw(:rollback)
    end
    assert_equal(3, seen.size)
    assert_equal([4, 7, 4, 6], fb.query('(always)').first['units'])
  end

  def test_simple_checking
    fb =
      Factbase::Inv.new(Factbase.new) do |p, v|
        raise(StandardError, 'oops') if v.is_a?(String) && p == 'b'
      end
    f = fb.insert
    f.a = 42
    assert_raises(StandardError) do
      f.b = 'here we should crash'
    end
    f.c = 256
    assert_equal(42, f.a)
    assert_equal(1, fb.query('(always)').each.to_a.size)
  end

  def test_pre_and_inv
    fb =
      Factbase::Inv.new(Factbase.new) do |p, v|
        raise(StandardError, 'oops') if v.is_a?(String) && p == 'b'
      end
    fb =
      Factbase::Pre.new(fb) do |f|
        f.id = 42
      end
    f = fb.insert
    assert_equal(42, f.id)
  end

  def test_checks_imported_facts
    src = Factbase.new
    src.insert.b = 'here we should crash'
    fb =
      Factbase::Inv.new(Factbase.new) do |p, v|
        raise(StandardError, 'oops') if v.is_a?(String) && p == 'b'
      end
    assert_raises(StandardError) { fb.import(src.export) }
    assert_equal(0, fb.size, 'A refused fact must not be imported')
  end

  def test_refuses_a_nil_factbase
    assert_raises(ArgumentError) { Factbase::Inv.new(nil) { |_p, _v| true } }
  end

  def test_checks_through_to_a_and_map_as_well
    fb =
      Factbase::Inv.new(Factbase.new) do |p, v|
        raise(StandardError, 'b cannot be a string') if p == 'b' && v.is_a?(String)
      end
    fb.insert.a = 1
    assert_raises(StandardError) { fb.query('(exists a)').to_a.each { |f| f.b = 'hello' } }
    assert_raises(StandardError) { fb.query('(exists a)').map { |f| f.b = 'hello' } }
    assert_raises(StandardError) { fb.query('(exists a)').first.b = 'hello' }
    assert_raises(StandardError) { fb.query('(exists a)').take(1).first.b = 'hello' }
  end

  def test_checks_through_find_and_select
    fb =
      Factbase::Inv.new(Factbase.new) do |p, v|
        raise(StandardError, 'invalid value') if p == 'x' && v.negative?
      end
    fb.insert.a = 1
    assert_raises(StandardError) { fb.query('(exists a)').find { |f| f.x = -5 } }
    assert_raises(StandardError) { fb.query('(exists a)').select { |f| f.x = -10 } }
  end
end
