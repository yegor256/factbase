# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/cached/cached_factbase'
require_relative '../../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestCachedScope < Factbase::Test
  def test_a_default_value_is_not_a_cached_selection
    [Hash.new([].freeze), Hash.new(false), Hash.new { flunk('read the hash default') }].each do |cache|
      base = Factbase.new
      base.insert.id = 1
      cached = Factbase::CachedFactbase.new(base, cache)
      query = cached.query('(exists id)')
      2.times { assert_equal([1], query.map(&:id)) }
      cached.insert.id = 2
      assert_equal([1, 2], query.map(&:id))
      assert_empty(cached.query('(never)').to_a)
    end
  end

  def test_does_not_share_the_answer_of_a_subset_query
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    fb.insert.foo = 2
    assert_equal(1, fb.query('(exists foo)', fb.each.to_a[0..0]).each.to_a.size)
    assert_equal(2, fb.query('(exists foo)').each.to_a.size)
  end

  def test_does_not_give_the_full_answer_to_a_subset_query
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    fb.insert.foo = 2
    assert_equal(2, fb.query('(exists foo)').each.to_a.size)
    assert_equal(1, fb.query('(exists foo)', fb.each.to_a[0..0]).each.to_a.size)
  end
end
