# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'loog'
require_relative '../../../lib/factbase/accum'
require_relative '../../../lib/factbase/syntax'
require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/join'
require_relative '../../test__helper'

# Test for 'as' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestJoin < Factbase::Test
  def test_join
    maps = [{ 'x' => 1, 'y' => 0, 'z' => 4 }, { 'x' => [2], 'bar' => [44, 55, 66] }]
    {
      '(join "foo_x<=x" (gt x 1))' => '(exists foo_x)',
      '(join "foo <=bar  " (exists bar))' => '(and (eq foo 44) (eq foo 55))',
      '(join "uuu" (eq x 1))' => '(absent uuu)',
      '(join "uuu <= fff" (eq fff 1))' => '(absent uuu)'
    }.each do |q, r|
      t = Factbase::Syntax.new(q).to_term
      maps.each do |m|
        f = Factbase::Accum.new(fact(m), {}, false)
        require_relative('../../../lib/factbase/logged')
        f = Factbase::Logged::Fact.new(f, log: Loog::NULL)
        next unless t.evaluate(f, maps, Factbase.new)
        assert(Factbase::Syntax.new(r).to_term.evaluate(f, [], Factbase.new), "#{q} -> #{f} doesn't match #{r}")
      end
    end
  end

  def test_rejects_mapping_with_extra_separator
    term = Factbase::Syntax.new('(join "left<=right<=unexpected" (always))').to_term
    assert_includes(
      assert_raises(RuntimeError) do
        term.evaluate(Factbase::Accum.new(fact({}), {}, false), [], Factbase.new)
      end.message,
      'left<=right<=unexpected'
    )
  end

  def test_rejects_mapping_with_an_empty_side
    fb = Factbase.new
    fb.insert.id = 1
    %w[x<= <=x x<=y<=].each do |j|
      assert_raises(RuntimeError, j) { fb.query("(join '#{j}' (eq id 1))").each.to_a }
    end
  end

  def test_rejects_mapping_with_a_param_name
    fb = Factbase.new
    fb.insert.id = 1
    %w[x<=$y $x<=y $y].each do |j|
      assert_includes(assert_raises(RuntimeError) { fb.query("(join '#{j}' (eq id 1))").each.to_a }.message, j)
    end
  end

  def test_join_forwards_the_outer_fact_to_a_concrete_selector
    maps = [{ 'x' => [1], 'title' => ['a'] }, { 'x' => [2], 'title' => ['b'] }]
    join = Factbase::Join.new(['name<=title', Factbase::Eq.new(%i[x $ref])])
    { 2 => 'b', 1 => 'a' }.each do |id, name|
      target = Factbase::Accum.new(fact('ref' => [id]), {}, false)
      assert(join.evaluate(target, maps, Factbase.new))
      assert_equal([name], target['name'])
    end
  end
end
