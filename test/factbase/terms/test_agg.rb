# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../../lib/factbase/syntax'
require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/agg'

require_relative '../../test__helper'

# Test for the 'agg' term.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestAgg < Factbase::Test
  def test_aggregation
    maps = [
      { 'x' => [1], 'y' => [0], 'z' => [4] },
      { 'x' => [2], 'y' => [42], 'z' => [3] },
      { 'x' => [3], 'y' => [42], 'z' => [5] },
      { 'x' => [4], 'y' => [42], 'z' => [2] },
      { 'x' => [5], 'y' => [42], 'z' => [1] },
      { 'x' => [8], 'y' => [0], 'z' => [6] }
    ]
    {
      '(eq x (agg (eq y 42) (min x)))' => '(eq x 2)',
      '(eq z (agg (eq y 0) (max z)))' => '(eq x 8)',
      '(eq x (agg (and (eq y 42) (gt z 1)) (max x)))' => '(eq x 4)',
      '(and (eq x (agg (eq y 42) (min x))) (eq z 3))' => '(eq x 2)',
      '(eq x (agg (eq y 0) (nth 0 x)))' => '(eq x 1)',
      '(eq x (agg (eq y 0) (first x)))' => '(eq x 1)',
      '(agg (eq foo 42) (always))' => '(eq x 1)'
    }.each do |q, r|
      t = Factbase::Syntax.new(q).to_term
      f = maps.find { |m| t.evaluate(fact(m), maps, Factbase.new) }
      refute_nil(f, "nothing found by: #{q}")
      assert(Factbase::Syntax.new(r).to_term.evaluate(fact(f), [], Factbase.new))
    end
  end

  def test_agg_with_invalid_arguments
    assert_includes(
      assert_raises(StandardError) do
        Factbase::Agg.new(%w[foo bar baz]).evaluate(fact({}), [], Factbase.new)
      end.message, "Too many (3) operands for 'agg' (2 expected)"
    )
    assert_includes(
      assert_raises(StandardError) do
        Factbase::Agg.new(['foo', 42]).evaluate(fact({}), [], Factbase.new)
      end.message, "A term is expected, but 'foo' provided"
    )
    assert_includes(
      assert_raises(StandardError) do
        Factbase::Agg.new([Factbase::Term.new(:eq, ['x', 1]), 'bar']).evaluate(fact({}), [], Factbase.new)
      end.message, "A term is expected, but 'bar' provided"
    )
  end

  def test_agg_with_correct_arguments
    assert_equal(
      42,
      Factbase::Agg.new([Factbase::Term.new(:eq, [:x, 42]), Factbase::Term.new(:sum, [:y])]).evaluate(
        fact,
        [
          { 'x' => [1], 'y' => [0] },
          { 'x' => [42], 'y' => [11] },
          { 'x' => [42], 'y' => [31] },
          { 'x' => [100], 'y' => [50] }
        ],
        Factbase.new
      )
    )
  end

  def test_passes_outer_query_params_to_selector
    fb = Factbase.new
    [['eng', 100], ['eng', 200], ['ops', 50]].each do |dept, salary|
      fact = fb.insert
      fact.dept = dept
      fact.salary = salary
    end
    %w[dept d x].each do |param|
      assert_equal(
        [200],
        fb.query("(eq salary (agg (eq dept $#{param}) (max salary)))").each(fb, param => ['eng']).map(&:salary),
        "parameter $#{param} wasn't passed to agg"
      )
    end
  end

  def test_names_the_term_that_needs_a_fact_in_an_aggregate
    fb = Factbase.new
    fb.insert.x = 1
    {
      '(exists x)' => 'exists',
      '(eq x 1)' => 'eq',
      '(plus x 1)' => 'plus',
      '(as foo 1)' => 'as',
      "(join 'k' (always))" => 'join',
      '(empty (always))' => 'empty'
    }.each do |inner, name|
      e = assert_raises(StandardError) { fb.query("(agg (always) #{inner})").one }
      assert_includes(e.message, "The '#{name}' term needs a fact and cannot be used as an aggregate", e.message)
    end
  end

  def test_as_term_in_agg_needs_a_fact
    fb = Factbase.new
    fb.insert.x = 1
    e =
      assert_raises(StandardError) do
        fb.query('(agg (always) (as foo 1))').one
      end
    assert_includes(e.message, "The 'as' term needs a fact and cannot be used as an aggregate", e.message)
  end

  def test_join_term_in_agg_needs_a_fact
    fb = Factbase.new
    fb.insert.x = 1
    e =
      assert_raises(StandardError) do
        fb.query("(agg (always) (join 'foo<=x' (always)))").one
      end
    assert_includes(e.message, "The 'join' term needs a fact and cannot be used as an aggregate", e.message)
  end

  def test_empty_term_in_agg_needs_a_fact
    fb = Factbase.new
    fb.insert.x = 1
    e =
      assert_raises(StandardError) do
        fb.query('(agg (always) (empty (always)))').one
      end
    assert_includes(e.message, "The 'empty' term needs a fact and cannot be used as an aggregate", e.message)
  end

  def test_nested_agg_with_nil_fact
    fb = Factbase.new
    fb.insert.x = 10
    fb.insert.x = 20
    assert_equal(20, fb.query('(agg (always) (agg (always) (max x)))').one)
    assert_equal([20], fb.query('(eq x (agg (always) (agg (always) (max x))))').each.map(&:x))
    assert_equal(
      10,
      Factbase::Agg.new([Factbase::Term.new(:always, []), Factbase::Term.new(:min, [:x])]).evaluate(
        nil, [{ 'x' => [10] }, { 'x' => [20] }], fb
      )
    )
  end

  def test_empty_parameter_does_not_expand_to_the_outer_property
    fb = Factbase.new
    %w[eng ops eng].each { |dept| fb.insert.dept = dept }
    count = '(agg (eq dept $dept) (count))'
    query = fb.query("(eq #{count} 0)")
    assert_equal(%w[eng ops eng], query.each(fb, dept: []).map(&:dept))
    assert_empty(query.each(fb, dept: %w[eng ops]).to_a)
    assert_empty(query.to_a)
    assert_equal(%w[eng eng], fb.query("(eq #{count} 2)").map(&:dept))
  end

  def test_empty_parameter_has_the_same_presence_in_each_and_one
    fb = Factbase.new
    fb.insert.id = 1
    query = fb.query('(exists $selected)')
    assert(query.one(fb, selected: []))
    assert_equal([1], query.each(fb, selected: []).map(&:id))
    refute(query.one)
    assert_empty(query.to_a)
  end

  def test_empty_stored_values_stay_absent_when_empty_parameters_are_bound
    plain = Factbase.new([{ 'id' => [1], 'dept' => [] }, { 'id' => [2], 'dept' => ['eng'] }])
    [plain, Factbase::IndexedFactbase.new(plain)].each do |fb|
      assert_equal([2], fb.query('(exists dept)').map(&:id))
      assert_equal([1], fb.query('(absent dept)').map(&:id))
      assert_equal([1, 2], fb.query('(exists $dept)').each(fb, dept: []).map(&:id))
      assert_equal([1, 2], fb.query('(eq (agg (eq dept $dept) (count)) 0)').each(fb, dept: []).map(&:id))
    end
  end
end
