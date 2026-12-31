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

  def test_checks_values_from_a_legacy_scalar_import
    seen = []
    fb = Factbase::Inv.new(Factbase.new) { |property, value| seen << [property, value] }
    fb.import(Marshal.dump([{ ready: false, 'n' => [1, 2] }]))
    assert_equal(1, fb.size)
    assert_equal([['ready', false], ['n', 1], ['n', 2]], seen)
  end

  def test_checks_imported_values_without_querying_the_probe
    src = Factbase.new
    f = src.insert
    f.id = 1
    f.score = 3
    f.score = 5
    src.insert.id = 2
    bytes = src.export
    seen = []
    fb = Factbase::Inv.new(Factbase.new) { |property, value| seen << [property, value] }
    original = Factbase.method(:new)
    Factbase.define_singleton_method(:new) do |*args|
      original.call(*args).tap do |probe|
        probe.define_singleton_method(:query) { |*| raise(StandardError, 'the import probe was queried') }
      end
    end
    begin
      fb.import(bytes)
    ensure
      Factbase.singleton_class.remove_method(:new)
    end
    assert_equal([['id', 1], ['score', 3], ['score', 5], ['id', 2]], seen, 'an imported value missed the invariant')
    assert_equal(2, fb.size, 'the checked facts were not imported')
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
