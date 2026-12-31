# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/unique'

require_relative '../../test__helper'

# Test for unique term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestUnique < Factbase::Test
  def test_unique
    t = Factbase::Unique.new([:foo])
    refute(t.evaluate(fact, [], Factbase.new))
    assert(t.evaluate(fact('foo' => 41), [], Factbase.new))
    refute(t.evaluate(fact('foo' => 41), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 1), [], Factbase.new))
  end

  def test_forgets_seen_values
    t = Factbase::Unique.new([:foo])
    t.evaluate(fact('foo' => 'Привет'), [], Factbase.new)
    t.forget
    assert(
      t.evaluate(fact('foo' => 'Привет'), [], Factbase.new),
      'the value seen before forgetting is not unique any more'
    )
  end

  def test_unique_when_one_value_is_new
    t = Factbase::Unique.new([:foo])
    assert(t.evaluate(fact('foo' => [1]), [], Factbase.new))
    assert(t.evaluate(fact('foo' => [1, 2]), [], Factbase.new))
    assert(t.evaluate(fact('foo' => [3]), [], Factbase.new))
    refute(t.evaluate(fact('foo' => [1, 2]), [], Factbase.new))
  end

  def test_unique_with_multiple_arguments
    t = Factbase::Term.new(:unique, %i[foo bar])
    assert(t.evaluate(fact('foo' => 1, 'bar' => 'a'), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 1, 'bar' => 'b'), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 2, 'bar' => 'a'), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 2, 'bar' => 'b'), [], Factbase.new))
    refute(t.evaluate(fact('foo' => 1, 'bar' => 'a'), [], Factbase.new))
    refute(t.evaluate(fact('foo' => 1, 'bar' => 'b'), [], Factbase.new))
  end

  def test_unique_stops_when_all_arguments_are_duplicates
    t = Factbase::Term.new(:unique, %i[foo bar baz])
    assert(t.evaluate(fact('foo' => 1, 'bar' => 'x', 'baz' => true), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 2, 'bar' => 'x', 'baz' => false), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 1, 'bar' => 'y', 'baz' => true), [], Factbase.new))
    assert(t.evaluate(fact('foo' => 2, 'bar' => 'x', 'baz' => true), [], Factbase.new))
    refute(t.evaluate(fact('foo' => 1, 'bar' => 'x', 'baz' => true), [], Factbase.new))
  end

  def test_refuses_fact_missing_one_of_several_operands
    refute(
      Factbase::Unique.new(%i[foo bar]).evaluate(fact('foo' => 1), [], Factbase.new),
      'the fact without bar is reported unique'
    )
  end

  def test_asks_for_a_property_when_there_is_none
    fb = Factbase.new
    (0..2).each { |i| fb.insert.a = i }
    e =
      assert_raises(Factbase::Term::Wrapped) do
        fb.query('(unique)').each.to_a
      end
    assert_includes(e.message, "Too few operands for 'unique' (at least 1 expected)", e.message)
  end

  def test_asks_for_a_property_inside_and
    fb = Factbase.new
    (0..2).each { |i| fb.insert.a = i }
    e =
      assert_raises(Factbase::Term::Wrapped) do
        fb.query('(and (exists a) (unique))').each.to_a
      end
    assert_includes(e.message, "Too few operands for 'unique' (at least 1 expected)", e.message)
  end
end
