# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/zero'

require_relative '../../test__helper'

# Test for 'zero' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestZero < Factbase::Test
  def test_deletes_only_numeric_zeros
    fb = Factbase.new
    [
      ['missing', []],
      ['text', ['0']],
      ['flag', [false]],
      ['fraction', [0.25]],
      ['multiple', [4, 0]],
      ['signed', [-0.0]]
    ].each do |name, balances|
      account = fb.insert
      account.name = name
      balances.each { |value| account.balance = value }
    end
    query = fb.query('(zero balance)')
    assert_equal(%w[multiple signed], query.each.map(&:name))
    assert_equal(2, query.delete!)
    assert_equal(%w[missing text flag fraction], fb.query('(always)').each.map(&:name))
  end

  def test_matches_a_computed_zero
    fb = Factbase.new
    [4, 5, 6].each do |price|
      item = fb.insert
      item.price = price
      item.paid = 5
    end
    assert_equal([5], fb.query('(zero (minus price paid))').each.map(&:price))
    assert_empty(fb.query('(zero (to_string (minus price paid)))').each.to_a)
    assert_equal([4, 6], fb.query('(not (zero (minus price paid)))').each.map(&:price))
  end

  def test_zero
    t = Factbase::Zero.new([:foo])
    assert(t.evaluate(fact('foo' => [0]), [], Factbase.new))
    assert(t.evaluate(fact('foo' => [10, 5, 6, -8, 'hey', 0, 9, 'fdsf']), [], Factbase.new))
    refute(t.evaluate(fact('foo' => [100]), [], Factbase.new))
    assert(t.evaluate(fact('foo' => [0.0]), [], Factbase.new))
    refute(t.evaluate(fact('foo' => [0.5]), [], Factbase.new))
    refute(t.evaluate(fact('foo' => []), [], Factbase.new))
    refute(t.evaluate(fact('bar' => []), [], Factbase.new))
  end
end
