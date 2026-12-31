# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/plus'

require_relative '../../test__helper'

# Test for 'plus' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestPlus < Factbase::Test
  def test_plus
    t = Factbase::Plus.new([:foo, 42])
    assert_equal(46, t.evaluate(fact('foo' => 4), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_rejects_a_duration_when_the_left_operand_is_a_number
    {
      [1, '2 days'] => "String can't be coerced into Integer",
      [1.5, '2 days'] => "String can't be coerced into Float"
    }.each do |operands, msg|
      assert_includes(
        assert_raises(StandardError, operands.inspect) do
          Factbase::Plus.new(operands).evaluate(fact, [], Factbase.new)
        end.message, msg, operands.inspect
      )
    end
    assert_equal(
      Time.utc(2026, 1, 3),
      Factbase::Plus.new([Time.utc(2026, 1, 1), '2 days']).evaluate(fact, [], Factbase.new),
      'a Time on the left stopped working'
    )
  end

  def test_plus_time
    t = Factbase::Plus.new([:foo, '12 days'])
    assert_equal(Time.parse('2024-01-13'), t.evaluate(fact('foo' => Time.parse('2024-01-01')), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_plus_time_seconds
    time = Time.utc(2000, 1, 1, 0, 0, 21)
    t = Factbase::Plus.new([:foo, '21 seconds'])
    assert_equal(time + 21, t.evaluate(fact('foo' => time), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_plus_time_minutesseconds
    time = Time.utc(2000, 1, 1, 0, 21, 0)
    t = Factbase::Plus.new([:foo, '21 minutes'])
    assert_equal(time + (21 * 60), t.evaluate(fact('foo' => time), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_plus_time_hoursminutes
    time = Time.utc(2000, 1, 1, 21, 0, 0)
    t = Factbase::Plus.new([:foo, '21 hours'])
    assert_equal(time + (21 * 60 * 60), t.evaluate(fact('foo' => time), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_plus_time_weeks
    time = Time.utc(2000, 1, 1, 0, 0, 0)
    t = Factbase::Plus.new([:foo, '3 weeks'])
    assert_equal(time + (3 * 60 * 60 * 24 * 7), t.evaluate(fact('foo' => time), [], Factbase.new))
    assert_nil(t.evaluate(fact, [], Factbase.new))
  end

  def test_plus_time_singular_units
    time = Time.utc(2024, 1, 1)
    { 'second' => 1, 'minute' => 60, 'day' => 60 * 60 * 24, 'week' => 60 * 60 * 24 * 7 }.each do |unit, secs|
      assert_equal(
        time + secs,
        Factbase::Plus.new([:foo, "1 #{unit}"]).evaluate(fact('foo' => time), [], Factbase.new),
        unit
      )
    end
  end

  def test_rejects_underscores_in_a_duration_of_plus
    fb = Factbase.new
    f = fb.insert
    f.start = Time.utc(2024, 1, 1)
    f.span = '1_0 days'
    assert_includes(
      assert_raises(StandardError) { fb.query('(as later (plus start span))').each.to_a }.message,
      "Amount '1_0' in '1_0 days' must be a whole number"
    )
  end
end
