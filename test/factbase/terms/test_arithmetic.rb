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

  def test_calculates_after_loading_each_operator_in_isolation
    require('open3')
    require('rbconfig')
    lib = File.expand_path('../../../lib', __dir__)
    { 'div' => 4, 'minus' => 6, 'times' => 16, 'plus' => 10 }.each do |name, expected|
      script = <<~RUBY
        require 'factbase/terms/#{name}'
        print Factbase::#{name.capitalize}.new([8, 2]).evaluate(nil, [], Factbase.new)
      RUBY
      out, err, status = Open3.capture3(RbConfig.ruby, '-I', lib, '-e', script)
      assert_predicate(status, :success?, "#{script} failed with #{err}")
      assert_equal(expected.to_s, out, name)
    end
  end
end
