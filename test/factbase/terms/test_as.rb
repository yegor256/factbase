# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/accum'
require_relative '../../../lib/factbase/syntax'
require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/as'

require_relative '../../test__helper'

# Test for 'as' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestAs < Factbase::Test
  def test_aliases
    maps = [
      { 'x' => [1], 'y' => [0], 't1' => [Time.now], 't2' => [Time.now] },
      { 'x' => [2], 'y' => [42], 't' => [Time.now] }
    ]
    {
      '(as foo (plus x 1))' => '(exists foo)',
      '(as foo (plus x y))' => '(gt foo 0)',
      '(as foo (plus bar 1))' => '(absent foo)',
      '(as foo (minus t1 t2))' => '(when (exists foo) (eq "Float" (type foo)))'
    }.each do |q, r|
      t = Factbase::Syntax.new(q).to_term
      maps.each do |m|
        f = Factbase::Accum.new(fact(m), {}, false)
        next unless t.evaluate(f, maps, Factbase.new)
        assert(Factbase::Syntax.new(r).to_term.evaluate(f, [], Factbase.new), "#{q} -> #{f}")
      end
    end
  end

  def test_projected_properties_cannot_hide_public_methods
    fb = Factbase.new
    fb.insert.value = 123
    %w[class all_properties _source].each do |name|
      ["(as #{name} value)", "(join '#{name}<=value' (always))"].each do |query|
        assert_includes(
          assert_raises(RuntimeError) { fb.query(query).to_a }.message,
          "Prohibited prop name '#{name}'", query
        )
      end
    end
    assert_equal(['value'], fb.query('(always)').first.all_properties)
  end

  def test_projected_properties_can_still_use_private_kernel_names
    fb = Factbase.new
    fb.insert.value = 123
    row = fb.query('(as warn value)').first
    assert_equal(123, row.warn)
    assert_equal([123], row['warn'])
  end
end
