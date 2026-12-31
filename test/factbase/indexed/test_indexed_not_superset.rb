# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../test__helper'

# Factbase test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedNotSuperset < Factbase::Test
  def test_keeps_the_facts_the_sub_term_only_guessed
    origin = Factbase.new
    100.times do |i|
      f = origin.insert
      f.a = i % 2
      f.b = i
    end
    fb = Factbase::IndexedFactbase.new(origin)
    [
      '(not (or (eq a 1) (eq b 3)))',
      '(not (and (exists b) (absent a)))',
      '(not (eq a 1))'
    ].each do |q|
      assert_equal(origin.query(q).each.to_a.size, fb.query(q).each.to_a.size, q)
    end
  end

  def test_negates_a_comparison_of_properties_on_the_same_fact
    origin = Factbase.new
    [[3, 3], [5, 6], [7, nil], [9, 8]].each do |planned, actual|
      task = origin.insert
      task.planned = planned
      task.actual = actual if actual
    end
    indexed = Factbase::IndexedFactbase.new(origin)
    mismatch = '(not (eq planned actual))'
    complete = "(and (exists actual) #{mismatch})"
    [origin, indexed].each do |fb|
      assert_equal([5, 7, 9], fb.query(mismatch).map(&:planned))
      assert_equal([5, 9], fb.query(complete).map(&:planned))
    end
  end

  def test_checks_all_values_when_reusing_a_negated_comparison
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    first = fb.insert
    first.planned = 5
    first.actual = 3
    first.actual = 5
    query = fb.query('(not (eq planned actual))')
    assert_empty(query.to_a)
    second = fb.insert
    second.planned = 8
    second.actual = 6
    second.actual = 7
    assert_equal([8], query.map(&:planned))
    second.actual = 8
    assert_empty(query.to_a)
  end
end
