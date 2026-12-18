# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/arithmetic'
require_relative '../../test__helper'

# Test for arithmetic terms.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestArithmetic < Factbase::Test
  def test_preserves_large_mixed_differences
    fb = Factbase.new
    near = 2**53
    assert_in_delta(1.0, fb.query("(plus #{near + 1} -#{near}.0)").one)
    assert_in_delta(-1.0, fb.query("(minus #{near}.0 #{near + 1})").one)
    fb.insert.total = near + 1
    assert_equal(1, fb.query("(gt (minus total #{near}.0) 0)").count)
    assert_equal(0, fb.query("(zero (minus total #{near}.0))").count)
  end

  def test_preserves_finite_large_mixed_scaling
    fb = Factbase.new
    amount = 10**400
    assert_in_epsilon(1e100, fb.query("(times #{amount} 1e-300)").one, 1e-14)
    assert_in_epsilon(1e100, fb.query("(times 1e-300 #{amount})").one, 1e-14)
    assert_in_epsilon(1e-100, fb.query("(div 1e300 #{amount})").one, 1e-14)
    assert_in_epsilon(1e100, fb.query("(div #{amount} 1e300)").one, 1e-14)
    assert_equal(-1, (1.0 / fb.query("(times #{amount} -0.0)").one).infinite?)
  end

  def test_refuses_to_multiply_a_time
    assert_raises(ArgumentError, 'multiplying a time is not refused') do
      Factbase::Arithmetic.new(:*, [:t, 2]).evaluate(fact('t' => Time.utc(2026, 1, 1)), [], Factbase.new)
    end
  end

  def test_refuses_to_divide_a_time
    assert_raises(ArgumentError, 'dividing a time is not refused') do
      Factbase::Arithmetic.new(:quo, [:t, 2]).evaluate(fact('t' => Time.utc(2026, 1, 1)), [], Factbase.new)
    end
  end

  def test_refuses_a_time_on_the_right_of_plus
    assert_raises(ArgumentError, 'a time on the right of plus is not refused') do
      Factbase::Arithmetic.new(:+, [60, :t]).evaluate(fact('t' => Time.utc(2026, 1, 1)), [], Factbase.new)
    end
  end

  def test_refuses_to_add_two_times
    assert_raises(ArgumentError, 'adding two times is not refused') do
      Factbase::Arithmetic.new(:+, %i[t t]).evaluate(fact('t' => Time.utc(2026, 1, 1)), [], Factbase.new)
    end
  end

  def test_subtracts_two_times
    assert_in_delta(
      3600.0,
      Factbase::Arithmetic.new(:-, %i[b a]).evaluate(
        fact('a' => Time.utc(2026, 1, 1, 10), 'b' => Time.utc(2026, 1, 1, 11)), [], Factbase.new
      ),
      0.001,
      'the distance between two times is not their difference in seconds'
    )
  end
end
