# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/nth'

require_relative '../../test__helper'

# Test for nth term.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestNth < Factbase::Test
  def test_reads_a_transaction_page_with_nth
    fb = Factbase.new([{}, { 'tag' => ['red'] }, { 'tag' => %w[blue green] }])
    fb.txn do |tx|
      page = tx.each.to_a.drop(1)
      result = Factbase::Nth.new([1, :tag]).evaluate(fact, page, tx)
      assert_instance_of(Array, result)
      assert_equal(%w[blue green], result)
      values = tx.query('(nth 1 tag)', page).one
      assert_equal(result, values)
      values.clear
      assert_equal(result, tx.query('(nth 1 tag)', page).one)
    end
  end

  def test_nth
    assert_equal(
      %w[2 3],
      Factbase::Nth.new([1, :number]).evaluate(
        fact,
        [{ 'number' => '1' }, { 'number' => %w[2 3] }, { 'number' => '4' }], Factbase.new
      )
    )
  end

  def test_reads_facts_inside_txn
    fb = Factbase.new
    fb.insert.id = 1
    fb.txn do |fbt|
      fbt.insert.id = 2
      assert_equal([[1], [2]], ['(eq id (first id))', '(eq id (nth 1 id))'].map { |q| fbt.query(q).each.map(&:id) })
    end
  end

  def test_reads_staged_values_at_both_positions
    fb = Factbase.new
    fb.insert.id = 1
    fb.insert.id = 2
    fb.txn do |fbt|
      fbt.query('(always)').each { |f| f.staged = f.id * 10 }
      assert_equal([10], fbt.query('(first staged)').one)
      assert_equal([20], fbt.query('(nth 1 staged)').one)
    end
  end

  def test_refuses_a_negative_position
    t = Factbase::Nth.new([-1, :letter])
    e =
      assert_raises(ArgumentError) do
        t.evaluate(fact, [{ 'letter' => 'a' }, { 'letter' => 'b' }], Factbase.new)
      end
    assert_includes(e.message, 'A non-negative position is expected, but -1 provided', e.message)
  end

  def test_nth_out_of_bounds
    assert_nil(
      Factbase::Nth.new([5, :letter]).evaluate(
        fact,
        [{ 'letter' => 'a' }, { 'letter' => 'b' }, { 'letter' => 'c' }], Factbase.new
      )
    )
  end

  def test_gives_nil_for_a_huge_position
    assert_nil(
      Factbase::Nth.new([99_999_999_999_999_999_999, :letter]).evaluate(nil, [{ 'letter' => 'a' }], Factbase.new)
    )
  end

  def test_modifying_returned_array_does_not_alter_fact_via_append
    fb = Factbase.new
    f = fb.insert
    f.x = 10
    f.x = 20
    fb.query('(nth 0 x)').one << 99
    assert_equal([10, 20], f['x'])
    assert_equal(10, f.x)
  end

  def test_modifying_returned_array_does_not_alter_fact_via_index_assignment
    fb = Factbase.new
    f = fb.insert
    f.x = 10
    f.x = 20
    fb.query('(nth 0 x)').one[0] = 99
    assert_equal([10, 20], f['x'])
    assert_equal(10, f.x)
  end

  def test_modifying_returned_array_at_nonzero_position_does_not_alter_fact
    fb = Factbase.new
    fb.insert.x = 1
    f = fb.insert
    f.x = 10
    f.x = 20
    v = fb.query('(nth 1 x)').one
    v << 99
    v[0] = 99
    assert_equal([10, 20], f['x'])
    assert_equal(10, f.x)
  end

  def test_imported_string_values_are_frozen
    source = Factbase.new
    source.insert.name = 'Other'
    source.insert.name = 'Alice'
    fb = Factbase.new
    fb.import(source.export)
    values = fb.query('(nth 1 name)').one
    assert_equal(['Alice'], values)
    assert_raises(FrozenError) { values.first.replace('Bob') }
    assert_equal('Alice', fb.query('(always)').to_a.last.name)
  end

  def test_evaluating_nth_returns_duplicate_of_array
    map = { 'num' => [1, 2, 3] }
    v = Factbase::Nth.new([0, :num]).evaluate(fact, [map], Factbase.new)
    v << 99
    v[0] = 42
    assert_equal([1, 2, 3], map['num'])
  end
end
