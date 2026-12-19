# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/either'

require_relative '../../test__helper'

# Test for the 'either' term.
# Author:: Volodya Lombrozo (volodya.lombrozo@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestEither < Factbase::Test
  def test_either_first_nil
    assert_equal([true], Factbase::Either.new([nil, Factbase::Always.new]).evaluate(fact, [], Factbase.new))
  end

  def test_either_first_not_nil
    assert_equal(
      [false],
      Factbase::Either.new([Factbase::Never.new, Factbase::Always.new]).evaluate(fact, [], Factbase.new)
    )
  end

  def test_either_does_not_evaluate_unused_fallback
    assert_equal(
      [42],
      Factbase::Either.new([42, Factbase::ToInteger.new(['unused fallback'])]).evaluate(fact, [], Factbase.new)
    )
  end

  def test_editing_either_result_preserves_both_parameter_lists
    fb = Factbase.new
    query = fb.query('(either $primary $fallback)')
    labels = [+'red', +'blue']
    %i[primary fallback].each do |source|
      chosen = query.one(fb, source => labels)
      chosen.first.replace('green')
      chosen.pop
      assert_equal(%w[red blue], labels, source.to_s)
      assert_equal(%w[red blue], query.one(fb, source => labels), source.to_s)
    end
  end

  def test_selected_literals_keep_their_frozen_state
    fb = Factbase.new
    assert_predicate(fb.query("(either 'first' 'second')").one.first, :frozen?)
    assert_predicate(fb.query("(at 0 (either missing 'second'))").one, :frozen?)
  end

  def test_selecting_a_time_does_not_expose_the_input_zone_to_changes
    fb = Factbase.new
    local = Time.new(2026, 1, 2, 3, 0, 0, '+03:00')
    stamp = fb.query('(at 1 $values)').one(fb, values: [false, local])
    assert_equal(10_800, stamp.utc_offset)
    assert_equal(Time.utc(2026, 1, 2), stamp.utc)
    assert_equal(10_800, local.utc_offset)
    assert_nil(fb.query('(at 2 $values)').one(fb, values: [false, local]))
  end
end
