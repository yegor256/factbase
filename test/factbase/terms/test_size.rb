# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/size'

require_relative '../../test__helper'

# Test for 'size' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSize < Factbase::Test
  def test_counts_one_value_for_a_literal
    fb = Factbase.new
    assert_equal(1, fb.query("(size 'tag')").one)
    assert_equal(fb.query('(size $v)').one(fb, v: 0), fb.query('(size 0)').one)
  end

  def test_size
    t = Factbase::Size.new([:foo])
    assert_equal(1, t.evaluate(fact('foo' => 41), [], Factbase.new))
    assert_equal(0, t.evaluate(fact('foo' => nil), [], Factbase.new))
    assert_equal(4, t.evaluate(fact('foo' => [1, 2, 3, 4]), [], Factbase.new))
    assert_equal(0, t.evaluate(fact('foo' => []), [], Factbase.new))
    assert_equal(1, t.evaluate(fact('foo' => ''), [], Factbase.new))
  end
end
