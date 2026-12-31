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
  def test_a_filter_can_match_the_last_value_of_an_alias
    fb = Factbase.new
    item = fb.insert
    item.ticket = 17
    item.tag = 'bug'
    item.tag = 'bug'
    item.tag = 'draft'
    item.tag = 'ready'
    other = fb.insert
    other.ticket = 18
    other.tag = 'bug'
    matches = fb.query('(and (as label tag) (eq label "ready"))').to_a
    assert_equal([17], matches.map(&:ticket))
    assert_equal(%w[bug bug draft ready], matches.first['label'])
    assert_equal(%w[bug bug draft ready], item['tag'])
    assert_nil(item['label'])
  end

  def test_the_alias_uses_all_parameter_values_on_each_run
    fb = Factbase.new
    fb.insert.ticket = 5
    query = fb.query('(as reviewers $team)')
    team = %w[ken may ann]
    first = query.each(fb, team: team).to_a.first
    assert_equal(%w[ken may ann], first['reviewers'])
    assert_equal(%w[mei sam], query.each(fb, team: %w[mei sam]).to_a.first['reviewers'])
    assert_equal(%w[ken may ann], first['reviewers'])
    assert_equal(%w[ken may ann], team)
    assert_empty(fb.query('(exists reviewers)').to_a)
  end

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
end
