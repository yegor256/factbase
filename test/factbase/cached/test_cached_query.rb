# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'loog'
require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/cached/cached_factbase'
require_relative '../../../lib/factbase/cached/cached_query'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../../lib/factbase/logged'
require_relative '../../../lib/factbase/sync/sync_factbase'
require_relative '../../../lib/factbase/term'
require_relative '../../test__helper'

# Query test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestCachedQuery < Factbase::Test
  def test_changing_a_scalar_does_not_change_queries_sharing_the_expression
    fb = Factbase::CachedFactbase.new(Factbase.new)
    query = fb.query('(concat "P-" "100")')
    query.one.replace('printed')
    assert(fb.query('(eq (concat "P-" "100") "P-100")').one)
    assert_equal('P-100', query.one)
    query = fb.query('(to_time 0)')
    query.one.localtime('+05:00')
    assert_predicate(query.one, :utc?)
  end

  def test_changing_a_value_in_an_uncached_answer_leaves_the_inner_term_intact
    fb = Factbase::CachedFactbase.new(Factbase.new)
    query = fb.query('(either (concat "P-" "100") $fallback)')
    query.one(fb, fallback: 'absent').first.replace('printed')
    assert_equal('P-100', fb.query('(concat "P-" "100")').one)
    assert_equal(['P-100'], query.one(fb, fallback: 'missing'))
  end

  def test_changing_an_array_element_does_not_change_cached_queries
    fb = Factbase::CachedFactbase.new(Factbase.new)
    expr = '(either (concat "P-" "100") (concat "Q-" "1"))'
    query = fb.query(expr)
    query.one.first.replace('printed')
    assert_equal(['P-100'], query.one)
    assert(fb.query("(eq #{expr} \"P-100\")").one)
  end

  def test_changing_a_time_in_a_list_does_not_change_the_cached_term
    fb = Factbase::CachedFactbase.new(Factbase.new)
    expr = '(either (to_time 0) (to_time 1))'
    query = fb.query(expr)
    query.one.first.localtime('+05:00')
    assert_predicate(query.one.first, :utc?)
    assert_predicate(fb.query("(either #{expr} (to_time 2))").one.first, :utc?)
  end

  def test_each_stops_when_the_caller_breaks
    fb = Factbase::CachedFactbase.new(Factbase.new, {})
    [1, 2, 3, 0, 4].each { |v| fb.insert.foo = v }
    seen = []
    fb.query('(and (gt foo -100) (eq (div 6 foo) (div 6 foo)))').each do |f|
      seen << f.foo
      break if seen.size == 2
    end
    assert_equal([1, 2], seen)
  end

  def test_queries_many_times
    fb = Factbase::CachedFactbase.new(Factbase.new)
    total = 5
    total.times { fb.insert }
    total.times do
      assert_equal(5, fb.query('(always)').each.to_a.size)
    end
  end

  def test_negates_correctly
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 42
    3.times do
      assert_equal(1, fb.query('(always)').each.to_a.size)
      assert_equal(0, fb.query('(not (always))').each.to_a.size)
    end
  end

  def test_aggregates_too
    fb = Factbase::IndexedFactbase.new(Factbase::CachedFactbase.new(Factbase.new))
    10_000.times do |i|
      f = fb.insert
      f.foo = i
      f.hello = 1
    end
    3.times do
      assert_equal(1, fb.query('(eq foo (agg (exists hello) (min foo)))').each.to_a.size)
    end
  end

  def test_joins_too
    fb = Factbase::IndexedFactbase.new(Factbase::CachedFactbase.new(Factbase.new))
    total = 10
    total.times do |i|
      f = fb.insert
      f.foo = i
      f.hello = 1
    end
    3.times do
      assert_equal(total, fb.query('(join "bar<=foo" (eq foo (agg (exists hello) (min foo))))').each.to_a.size)
    end
  end

  def test_works_with_logging
    fb = Factbase::CachedFactbase.new(Factbase::Logged.new(Factbase.new, Loog::NULL))
    total = 10
    total.times do |i|
      f = fb.insert
      f.foo = i
      f.hello = 1
    end
    3.times do
      [
        '(exists foo)',
        '(and (gt foo -99) (exists hello))',
        '(and (lt hello 1000.44) (exists foo) (not (exists bar)))'
      ].each do |q|
        assert_equal(total, fb.query(q).each.to_a.size)
      end
    end
  end

  def test_caches_while_being_decorated
    fb = Factbase::SyncFactbase.new(Factbase::CachedFactbase.new(Factbase.new))
    10_000.times do |i|
      f = fb.insert
      f.foo = i
      f.hello = 1
    end
    3.times do
      assert_equal(1, fb.query('(eq foo (agg (exists hello) (min foo)))').each.to_a.size)
    end
  end

  def test_deletes_too
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    fb.query('(eq foo 1)').delete!
    assert_equal(0, fb.query('(always)').each.to_a.size)
  end

  def test_forgets_rows_cached_by_the_deleting_query
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.a = 1
    assert_equal(1, fb.query('(eq a (agg (exists a) (max a)))').delete!)
    assert_equal(0, fb.size)
    assert_equal(0, fb.query('(exists a)').each.to_a.size)
  end

  def test_forgets_rows_cached_by_the_deleting_query_inside_txn
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.a = 1
    fb.txn do |fbt|
      fbt.query('(eq a (agg (exists a) (max a)))').delete!
      assert_equal(0, fbt.query('(exists a)').each.to_a.size)
    end
    assert_equal(0, fb.query('(exists a)').each.to_a.size)
  end

  def test_keeps_nil_result_of_one
    seed = Random.new_seed
    origin = Factbase.new
    query = Factbase::CachedFactbase.new(origin, {}).query('(agg (exists foo) (max foo))')
    query.one(origin, {})
    origin.insert.foo = "дубок #{Random.new(seed).rand(1_000_000)}"
    assert_nil(query.one(origin, {}), "nil result of one is evaluated again instead of being cached, seed #{seed}")
  end

  def test_drops_nil_result_of_one_after_insert
    seed = Random.new_seed
    fb = Factbase::CachedFactbase.new(Factbase.new, {})
    query = fb.query('(agg (exists foo) (max foo))')
    query.one(fb, {})
    value = "ёлка #{Random.new(seed).rand(1_000_000)}"
    fb.insert.foo = value
    assert_equal(value, query.one(fb, {}), "cached nil result of one survives an insert, seed #{seed}")
  end

  def test_drops_nil_result_of_one_after_property_change
    seed = Random.new_seed
    fb = Factbase::CachedFactbase.new(Factbase.new, {})
    fb.insert
    query = fb.query('(agg (exists bar) (max bar))')
    query.one(fb, {})
    value = "берёза #{Random.new(seed).rand(1_000_000)}"
    fb.query('(always)').each.first.bar = value
    assert_equal(value, query.one(fb, {}), "cached nil result of one survives a property change, seed #{seed}")
  end

  def test_drops_nil_result_of_one_after_txn
    seed = Random.new_seed
    fb = Factbase::CachedFactbase.new(Factbase.new, {})
    query = fb.query('(agg (exists foo) (max foo))')
    query.one(fb, {})
    value = "сосна #{Random.new(seed).rand(1_000_000)}"
    fb.txn { |fbt| fbt.insert.foo = value }
    assert_equal(value, query.one(fb, {}), "cached nil result of one survives a transaction, seed #{seed}")
  end

  def test_returns_number_of_facts_yielded
    fb = Factbase::CachedFactbase.new(Factbase.new)
    3.times { |i| fb.insert.x = i }
    query = fb.query('(exists x)')
    assert_equal(3, query.each { |f| f })
    assert_equal(3, query.each { |f| f })
  end

  def test_keeps_rows_apart_for_different_factbase_contexts
    base = Factbase.new
    base.insert.value = 7
    one = Factbase.new
    one.insert
    two = Factbase.new
    2.times { two.insert }
    Factbase::Term.new(:defn, [:context_is_single, 'fb.size == 1']).evaluate(nil, [], base)
    begin
      query = Factbase::CachedQuery.new(base.query('(context_is_single)'), {}, base)
      assert_equal(1, query.each(one).to_a.size)
      assert_equal(0, query.each(two).to_a.size)
    ensure
      Factbase::Term.new(:undef, [:context_is_single]).evaluate(nil, [], base)
    end
  end

  def test_queries_a_utf16_and_utf32_string_operand
    %w[UTF-16LE UTF-32BE].each do |enc|
      plain = Factbase.new
      plain.insert.foo = 'дуб'.encode(enc)
      cached = Factbase::CachedFactbase.new(Factbase.new, {})
      cached.insert.foo = 'дуб'.encode(enc)
      indexed = Factbase::IndexedFactbase.new(Factbase.new, {})
      indexed.insert.foo = 'дуб'.encode(enc)
      term = Factbase::Term.new(:eq, [:foo, 'дуб'.encode(enc)])
      assert_equal(1, plain.query(term).each.to_a.size, enc)
      assert_equal(1, cached.query(term).each.to_a.size, enc)
      assert_equal(1, indexed.query(term).each.to_a.size, enc)
      negated = Factbase::Term.new(:not, [Factbase::Term.new(:eq, [:foo, 'дуб'.encode(enc)])])
      negated.redress!(Factbase::IndexedTerm, idx: {})
      assert_equal(0, indexed.query(negated).each.to_a.size, enc)
    end
  end

  def test_prints_a_non_utf8_string_operand_safely
    utf16 = Factbase::Term.new(:eq, [:foo, 'дуб'.encode('UTF-16LE')]).to_s
    assert_predicate(utf16, :valid_encoding?)
    refute_equal(
      utf16, Factbase::Term.new(:eq, [:foo, 'дуб'.encode('UTF-32BE')]).to_s,
      'the same text in two encodings printed identically'
    )
  end

  def test_keeps_string_encodings_apart_in_the_cache
    fb = Factbase::CachedFactbase.new(Factbase.new, {})
    fb.insert.foo = 'дуб'.encode('UTF-16LE')
    assert_equal(1, fb.query(Factbase::Term.new(:eq, [:foo, 'дуб'.encode('UTF-16LE')])).each.to_a.size)
    assert_equal(0, fb.query(Factbase::Term.new(:eq, [:foo, 'дуб'])).each.to_a.size)
  end

  def test_queries_an_invalid_utf8_string_operand
    bad = "\xFF".b.force_encoding('UTF-8')
    plain = Factbase.new
    plain.insert.city = bad.dup
    assert_equal(1, plain.query(Factbase::Term.new(:eq, [:city, bad])).each.to_a.size)
    assert_predicate(Factbase::Term.new(:eq, [:city, bad]).to_s, :valid_encoding?)
    cached = Factbase::CachedFactbase.new(Factbase.new, {})
    cached.insert.city = bad.dup
    assert_equal(1, cached.query(Factbase::Term.new(:eq, [:city, bad])).each.to_a.size)
  end

  def test_prints_the_same_bytes_in_different_encodings_apart
    latin = Factbase::Term.new(:eq, [:city, "\xE9".b.force_encoding('ISO-8859-1')]).to_s
    windows = Factbase::Term.new(:eq, [:city, "\xE9".b.force_encoding('Windows-1251')]).to_s
    binary = Factbase::Term.new(:eq, [:city, "\xE9".b]).to_s
    refute_equal(latin, windows, 'ISO-8859-1 and Windows-1251 bytes printed identically')
    refute_equal(latin, binary, 'ISO-8859-1 and binary bytes printed identically')
    refute_equal(windows, binary, 'Windows-1251 and binary bytes printed identically')
  end

  def test_does_not_let_the_caller_change_the_cached_answer
    fb = Factbase::CachedFactbase.new(Factbase.new)
    f = fb.insert
    f.a = 1
    f.a = 2
    query = '(agg (exists a) (first a))'
    fb.query(query).one << 99
    assert_equal([1, 2], fb.query(query).one)
  end
end
