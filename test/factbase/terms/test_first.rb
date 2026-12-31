# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/first'

require_relative '../../test__helper'

# Test for 'first' term.
# Author:: Vlodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestFirst < Factbase::Test
  def test_reads_a_transaction_page_with_first
    fb = Factbase.new([{ 'id' => [1] }, { 'id' => [2] }])
    fb.txn do |tx|
      page = tx.each.to_a.drop(1)
      result = Factbase::First.new([:id]).evaluate(fact, page, tx)
      assert_instance_of(Array, result)
      assert_equal([2], result)
      values = tx.query('(first id)', page).one
      assert_equal(result, values)
      values.clear
      assert_equal(result, tx.query('(first id)', page).one)
    end
  end

  def test_first_several
    maps = [{ 'first' => 1 }, { 'first' => 2 }, { 'first' => 3 }]
    term = Factbase::First.new([:first])
    assert_equal(1, term.evaluate(fact, maps, Factbase.new))
    assert_equal(2, term.evaluate(fact, maps[1..], Factbase.new))
    assert_equal(3, term.evaluate(fact, maps[2..], Factbase.new))
  end

  def test_first_absent
    assert_nil(Factbase::First.new([:absent]).evaluate(fact, {}, Factbase.new))
  end

  def test_modifying_returned_array_does_not_alter_fact_via_append
    fb = Factbase.new
    f = fb.insert
    f.x = 10
    f.x = 20
    fb.query('(first x)').one << 99
    assert_equal([10, 20], f['x'])
    assert_equal(10, f.x)
  end

  def test_modifying_returned_array_does_not_alter_fact_via_index_assignment
    fb = Factbase.new
    f = fb.insert
    f.x = 10
    f.x = 20
    fb.query('(first x)').one[0] = 99
    assert_equal([10, 20], f['x'])
    assert_equal(10, f.x)
  end

  def test_imported_string_values_are_frozen
    source = Factbase.new
    source.insert.name = 'Alice'
    fb = Factbase.new
    fb.import(source.export)
    values = fb.query('(first name)').one
    assert_equal(['Alice'], values)
    assert_raises(FrozenError) { values.first.replace('Bob') }
    assert_equal('Alice', fb.query('(always)').first.name)
  end

  def test_evaluating_first_returns_duplicate_of_array
    map = { 'num' => [1, 2, 3] }
    v = Factbase::First.new([:num]).evaluate(fact, [map], Factbase.new)
    v << 99
    v[0] = 42
    assert_equal([1, 2, 3], map['num'])
  end
end
