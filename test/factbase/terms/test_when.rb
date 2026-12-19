# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/when'

require_relative '../../test__helper'

# Test for the 'when' term.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestWhen < Factbase::Test
  def test_positive
    [
      [Factbase::Always.new, Factbase::Always.new, 'always then always'],
      [Factbase::Never.new, Factbase::Always.new, 'never then always'],
      [Factbase::Never.new, Factbase::Never.new, 'never then never'],
      [Factbase::Unique.new([:foo]), Factbase::Eq.new([:bar, 42]), 'unique foo then eq bar 42'],
      [Factbase::Eq.new([:bar, 52]), Factbase::Eq.new([:bar, 42]), 'eq bar 52 then eq bar 42']
    ].each do |first, second, msg|
      assert(Factbase::When.new([first, second]).evaluate(fact({ 'foo' => 32, 'bar' => 42 }), [], Factbase.new), msg)
    end
  end

  def test_negative
    [
      [Factbase::Always.new, Factbase::Never.new, 'always then never'],
      [Factbase::Always.new, Factbase::Eq.new([:bar, 52]), 'always then eq bar 52'],
      [Factbase::Unique.new([:foo]), Factbase::Eq.new([:bar, 52]), 'unique foo then eq bar 52']
    ].each do |first, second, msg|
      refute(Factbase::When.new([first, second]).evaluate(fact({ 'foo' => 22, 'bar' => 42 }), [], Factbase.new), msg)
    end
  end

  def test_reads_a_boolean_wrapped_in_an_array
    fb = Factbase.new
    f = fb.insert
    f.id = 1
    f.active = false
    f = fb.insert
    f.id = 2
    f.active = true
    {
      '(when (either active (never)) (never))' => [1],
      '(when (always) (either active (never)))' => [2]
    }.each do |q, ids|
      assert_equal(ids, fb.query(q).each.map { |x| x['id'].first }, q)
    end
  end

  def test_rejects_a_non_term_operand
    fb = Factbase.new
    fb.insert.foo = 42
    ['(when 42 (always))', '(when (always) 42)'].each do |q|
      assert_includes(
        assert_raises(StandardError, q) do
          fb.query(q).each.to_a
        end.message, "A term is expected, but '42' provided", q
      )
    end
  end

  def test_boolean_literals_in_either_position
    fb = Factbase.new
    [true, false].repeated_permutation(2) do |condition, consequence|
      assert_equal(!condition || consequence, fb.query("(when #{condition} #{consequence})").one)
    end
  end

  def test_reads_boolean_properties_and_parameters_like_other_logical_terms
    fb = Factbase.new
    [false, true].repeated_permutation(2).with_index do |(condition, consequence), index|
      row = fb.insert
      row.id = index
      row.active = condition
      row.paid = consequence
    end
    assert_equal([0, 1, 3], fb.query('(when active paid)').map(&:id))
    assert_equal([0, 1], fb.query('(when active $ok)').each(fb, ok: [false]).map(&:id))
    assert_equal([1, 3], fb.query('(when $required paid)').each(fb, required: [true]).map(&:id))
    assert_equal([0, 1, 2, 3], fb.query('(when missing paid)').map(&:id))
  end

  def test_rejects_a_non_boolean_property_only_when_it_is_read
    fb = Factbase.new
    fb.insert.code = 42
    assert_equal([42], fb.query('(when false code)').map(&:code))
    ['(when true code)', '(when code true)'].each do |text|
      assert_includes(assert_raises(RuntimeError) { fb.query(text).to_a }.message, 'Boolean is expected')
    end
  end
end
