# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/sum'

require_relative '../../test__helper'

# Test for sum term.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSum < Factbase::Test
  def test_preserves_small_adjustments_when_large_amounts_cancel
    fb = Factbase.new
    fb.insert.amount = 1.0e16
    correction = fb.insert
    correction.amount = 1.0
    correction.amount = -1.0e16
    assert_in_delta(1.0, fb.query('(agg (always) (sum amount))').one)
  end

  def test_avoids_intermediate_overflow_when_final_total_is_representable
    {
      [1.0e308, 1.0e308, -1.0e308, -1.0e308] => 0.0,
      [1.0e308, -1.0e308, 1.0e308, -1.0e308] => 0.0,
      [1.0e308, 1.0e308, -1.0e308, -1.0e308, 1.0] => 1.0,
      [1.0e308, 1.0e308] => Float::INFINITY,
      [-1.0e308, -1.0e308] => -Float::INFINITY,
      [1.0e308, 1.0e308, -1.0e308] => 1.0e308,
      [1.0e308, 1.0e308, 1.0e308, -1.0e308] => Float::INFINITY,
      [-1.0e308, -1.0e308, -1.0e308, 1.0e308] => -Float::INFINITY,
      [1.0e16, 1.0, -1.0e16] => 1.0,
      [1.0e308, 1.0, -1.0e308] => 1.0,
      [Float::MAX, Float::MAX, -Float::MAX, -Float::MAX, Float::MIN] => Float::MIN,
      [Float::MAX, Float::MAX, Float::MAX, -Float::MAX, -Float::MAX] => Float::MAX
    }.each do |values, expected|
      fb = Factbase.new
      values.each { |val| fb.insert.amount = val }
      actual = fb.query('(agg (always) (sum amount))').one
      assert_instance_of(Float, actual, values.inspect)
      assert_equal(expected, actual, values.inspect)
    end
  end

  def test_produces_order_independent_results_for_intermediate_overflow
    base = [1.0e308, 1.0e308, -1.0e308, -1.0e308, 1.0]
    base.permutation.each do |order|
      fb = Factbase.new
      order.each { |val| fb.insert.amount = val }
      assert_in_delta(1.0, fb.query('(agg (always) (sum amount))').one, 0.0, order.inspect)
    end
  end

  def test_rounds_overflow_subnormal_and_halfway_ties_exactly
    sum = Factbase::Sum.new([:val])
    max_minus = (2.0**970) - 1
    half = 2.0**970
    just_below_two = Math.ldexp((1 << 53) - 1, -52)
    below_half = Math.ldexp((1 << 52) - 1, -105)
    small = Math.ldexp((1 << 52) + 1, -1068)
    cancel = Math.ldexp(-(1 << 52), -1068)
    {
      [Float::MAX, max_minus] => Float::MAX,
      [Float::MAX, half] => Float::INFINITY,
      [-Float::MAX, -half] => -Float::INFINITY,
      [1.0, 2.0**-53, 2.0**-1074] => 1.0 + Float::EPSILON,
      [just_below_two, 2.0**-53] => 2.0,
      [just_below_two, below_half] => just_below_two,
      [1.0e100, 1.0, 1.0e-100, -1.0e100, -1.0] => 1.0e-100,
      [5.0e-324, 5.0e-324, -5.0e-324] => 5.0e-324,
      [-5.0e-324, -5.0e-324] => -2.0 * 5.0e-324,
      [Float::MIN - 5.0e-324, 5.0e-324] => Float::MIN,
      [small, cancel] => Math.ldexp(1.0, -1068)
    }.each do |values, expected|
      assert_equal(expected, sum.evaluate(fact, [{ 'val' => values }], Factbase.new), values.inspect)
    end
  end

  def test_handles_non_finite_float_inputs_and_still_validates_remaining_values
    sum = Factbase::Sum.new([:val])
    inf = Float::INFINITY
    neg_inf = -Float::INFINITY
    nan = Float::NAN
    assert_equal(inf, sum.evaluate(fact, [{ 'val' => [inf, 1.0e308, -1.0e308] }], Factbase.new))
    assert_equal(inf, sum.evaluate(fact, [{ 'val' => [inf, inf] }], Factbase.new))
    assert_equal(neg_inf, sum.evaluate(fact, [{ 'val' => [neg_inf, neg_inf] }], Factbase.new))
    assert_equal(inf, sum.evaluate(fact, [{ 'val' => [1.0e308, 1.0e308, inf] }], Factbase.new))
    assert_equal(neg_inf, sum.evaluate(fact, [{ 'val' => [1.0e308, 1.0e308, neg_inf] }], Factbase.new))
    assert_predicate(sum.evaluate(fact, [{ 'val' => [inf, neg_inf] }], Factbase.new), :nan?)
    assert_predicate(sum.evaluate(fact, [{ 'val' => [inf, nan] }], Factbase.new), :nan?)
    assert_predicate(sum.evaluate(fact, [{ 'val' => [nan, 1.0] }], Factbase.new), :nan?)
    assert_predicate(sum.evaluate(fact, [{ 'val' => [1.0, nan] }], Factbase.new), :nan?)
    assert_predicate(
      sum.evaluate(fact, [{ 'val' => [1.0e308, 1.0e308, -1.0e308, -1.0e308, nan] }], Factbase.new),
      :nan?
    )
    assert_raises(ArgumentError) do
      sum.evaluate(fact, [{ 'val' => [inf, 'oops'] }], Factbase.new)
    end
  end

  def test_preserves_types_for_integers_zero_floats_and_mixed_large_numbers
    sum = Factbase::Sum.new([:val])
    int_only = sum.evaluate(fact, [{ 'val' => [10, 20, 30] }], Factbase.new)
    assert_instance_of(Integer, int_only)
    assert_equal(60, int_only)
    big_cancel = sum.evaluate(fact, [{ 'val' => [10**400, -(10**400)] }], Factbase.new)
    assert_instance_of(Integer, big_cancel)
    assert_equal(0, big_cancel)
    zero_float = sum.evaluate(fact, [{ 'val' => [0.0] }], Factbase.new)
    assert_instance_of(Float, zero_float)
    assert_in_delta(0.0, zero_float, 0.0)
    int_zero_float = sum.evaluate(fact, [{ 'val' => [10, 0.0] }], Factbase.new)
    assert_instance_of(Float, int_zero_float)
    assert_in_delta(10.0, int_zero_float, 0.0)
    cancel_float = sum.evaluate(fact, [{ 'val' => [1.0, -1.0] }], Factbase.new)
    assert_instance_of(Float, cancel_float)
    assert_in_delta(0.0, cancel_float, 0.0)
    {
      [10**400, -(10**400), 1.0] => 1.0,
      [1.0, 10**400, -(10**400)] => 1.0,
      [2 * (10**308), -1.0e308] => 1.0e308,
      [10**400, 1.0] => Float::INFINITY,
      [-(10**400), 1.0] => -Float::INFINITY
    }.each do |values, expected|
      assert_equal(expected, sum.evaluate(fact, [{ 'val' => values }], Factbase.new), values.inspect)
    end
  end

  def test_streams_single_pass_enumerator_and_long_float_sequence
    visits = 0
    source = [1.0e308, 1.0e308, -1.0e308, -1.0e308, 1.0]
    assert_in_delta(
      1.0,
      Factbase::Sum.new([:amount]).evaluate(
        fact,
        Enumerator.new do |yielder|
          source.each do |val|
            visits += 1
            yielder << { 'amount' => val }
          end
        end,
        Factbase.new
      ),
      0.0
    )
    assert_equal(5, visits)
    seed = Random.new_seed
    rnd = Random.new(seed)
    values =
      Array.new(5_000) do
        sample = ((rnd.rand * 2.0) - 1.0) * (10.0**rnd.rand(-20..20))
        [sample, -sample]
      end.flatten
    values.shuffle!(random: rnd)
    values.push(1.0e308, 1.0e308, -1.0e308, -1.0e308, 42.5)
    assert_in_delta(
      42.5,
      Factbase::Sum.new([:amount]).evaluate(fact, values.map { |val| { 'amount' => val } }, Factbase.new),
      0.0,
      "long stream disagreed, seed #{seed}"
    )
  end

  def test_sum_regular_values
    assert_equal(
      60,
      Factbase::Sum.new([:value]).evaluate(
        fact, [{ 'value' => 10 }, { 'value' => 20 }, { 'value' => 30 }],
        Factbase.new
      )
    )
  end

  def test_sum_with_absent_values
    assert_equal(
      0,
      Factbase::Sum.new([:absent]).evaluate(fact, [{ 'value' => 40 }, {}, { 'value' => 50 }], Factbase.new)
    )
  end

  def test_sums_all_values_of_one_fact
    assert_equal(
      65,
      Factbase::Sum.new([:cost]).evaluate(
        fact, [{ 'cost' => [10, 20, 30] }, { 'cost' => 5 }], Factbase.new
      )
    )
  end

  def test_refuses_non_number_after_the_first_value
    assert_includes(
      assert_raises(ArgumentError) do
        Factbase::Sum.new([:cost]).evaluate(fact, [{ 'cost' => [10, 'oops'] }], Factbase.new)
      end.message, "The value 'oops' of the 'cost' property is not a number"
    )
  end

  def test_refuses_extra_operands
    assert_includes(
      assert_raises(ArgumentError) do
        Factbase::Sum.new(%i[a b]).evaluate(fact, [{ 'a' => 1, 'b' => 10 }], Factbase.new)
      end.message,
      "Too many (2) operands for 'sum' (1 expected)"
    )
  end

  def test_names_the_property_and_the_value
    fb = Factbase.new
    fb.insert.name = 'alice'
    assert_includes(
      assert_raises(StandardError) do
        fb.query('(gt (sum name) 0)').each.to_a
      end.message, "The value 'alice' of the 'name' property is not a number"
    )
  end

  def test_sum_when_middle_facts_lack_property_integers
    assert_equal(
      60,
      Factbase::Sum.new([:val]).evaluate(
        fact,
        [
          { 'val' => 10 },
          { 'other' => 99 },
          {},
          { 'val' => 20 },
          { 'extra' => 'info' },
          { 'val' => 30 }
        ],
        Factbase.new
      )
    )
  end

  def test_sum_when_first_middle_and_last_facts_lack_property_integers
    assert_equal(
      50,
      Factbase::Sum.new([:score]).evaluate(
        fact,
        [
          {},
          { 'score' => 15 },
          { 'note' => 'skip me' },
          {},
          { 'score' => 25 },
          { 'score' => 10 },
          {}
        ],
        Factbase.new
      )
    )
  end

  def test_sum_when_middle_facts_lack_property_floats
    assert_in_delta(
      7.0,
      Factbase::Sum.new([:price]).evaluate(
        fact,
        [
          { 'price' => 1.25 },
          { 'name' => 'apple' },
          {},
          { 'price' => 2.5 },
          { 'sku' => 123 },
          { 'price' => 3.25 }
        ],
        Factbase.new
      ),
      0.0001
    )
  end

  def test_sum_when_middle_facts_lack_property_mixed_numbers
    assert_in_delta(
      32.0,
      Factbase::Sum.new([:delta]).evaluate(
        fact,
        [
          { 'delta' => 10 },
          {},
          { 'delta' => 2.5 },
          { 'label' => 'tag' },
          { 'delta' => 15 },
          { 'delta' => 4.5 }
        ],
        Factbase.new
      ),
      0.0001
    )
  end

  def test_sum_when_middle_facts_lack_property_with_array_values
    assert_equal(
      80,
      Factbase::Sum.new([:points]).evaluate(
        fact,
        [
          { 'points' => [10, 5] },
          {},
          { 'comment' => 'no points' },
          { 'points' => [20, 15] },
          {},
          { 'points' => 30 }
        ],
        Factbase.new
      )
    )
  end

  def test_sum_query_when_middle_facts_lack_property
    fb = Factbase.new
    fb.insert.cost = 100
    fb.insert.title = 'middle fact without cost'
    fb.insert.cost = 250
    fb.insert.flag = true
    fb.insert.cost = 150
    assert_equal(5, fb.query('(eq (sum cost) 500)').each.to_a.size)
    assert_equal([100, 250, 150], fb.query('(and (exists cost) (eq (sum cost) 500))').each.to_a.map(&:cost))
  end

  def test_sum_agg_query_when_middle_facts_lack_property_floats
    fb = Factbase.new
    fb.insert.weight = 10.5
    fb.insert.desc = 'item without weight'
    fb.insert.weight = 20.5
    fb.insert.total = 31.0
    matched = fb.query('(eq total (agg (always) (sum weight)))').each.to_a
    assert_equal(1, matched.size)
    assert_in_delta(31.0, matched[0].total, 0.0001)
  end
end
