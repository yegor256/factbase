# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/cached/cached_factbase'

require_relative '../../test__helper'

# Query test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestCachedFactbase < Factbase::Test
  def test_preserves_the_decorator_inside_a_transaction
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.txn do |txn|
      assert_instance_of(Factbase::CachedFactbase, txn)
      txn.insert.x = 42
      assert_equal([42], txn.query('(always)').map(&:x))
    end
    assert_equal([42], fb.query('(always)').map(&:x))
  end

  def test_scopes_sums_to_the_owner
    cache = {}
    context = Factbase.new
    left = Factbase::CachedFactbase.new(Factbase.new([{ 'x' => [2] }]), cache)
    right = Factbase::CachedFactbase.new(Factbase.new([{ 'x' => [5] }]), cache)
    assert_equal(2, left.query('(sum x)').one(context))
    assert_equal(5, right.query('(sum x)').one(context))
    assert_equal(2, left.query('(sum x)').one(context))
    assert_equal(5, right.query('(sum x)').one(context))
  end

  def test_scopes_rows_with_a_shared_context
    cache = {}
    context = Factbase.new
    left = Factbase::CachedFactbase.new(Factbase.new([{ 'x' => [2] }]), cache)
    right = Factbase::CachedFactbase.new(Factbase.new([{ 'x' => [5] }]), cache)
    assert_equal([2], left.query('(always)').each(context).map(&:x))
    assert_equal([5], right.query('(always)').each(context).map(&:x))
    assert_equal([2], left.query('(always)').each(context).map(&:x))
    assert_equal([5], right.query('(always)').each(context).map(&:x))
  end

  def test_edits_only_the_queried_factbase
    cache = {}
    context = Factbase.new
    left = Factbase.new([{ 'x' => [2] }])
    right = Factbase.new([{ 'x' => [5] }])
    Factbase::CachedFactbase.new(left, cache).query('(always)').each(context).to_a
    Factbase::CachedFactbase.new(right, cache).query('(always)').each(context) { |fact| fact.seen = true }
    assert_empty(left.query('(exists seen)').to_a)
    assert_equal([5], right.query('(exists seen)').map(&:x))
  end

  def test_inserts_and_queries
    fb = Factbase::CachedFactbase.new(Factbase.new)
    f = fb.insert
    f.foo_bar = 1
    f.bar = 'test'
    assert_equal(1, fb.query('(and (eq foo_bar 1) (eq bar "test"))').each.to_a.size)
  end

  def test_joins_into_every_fact
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.name = 'a'
    fb.insert.name = 'b'
    assert_equal(
      [%w[a b], %w[a b]],
      fb.query('(and (exists name) (join "all<=name" (always)))').each.map { |f| f['all'] }
    )
  end

  def test_evaluates_a_defn_term_for_every_fact
    Factbase::Term.new(:defn, [:foo_is_bar, 'fact["foo"].first == "bar"']).evaluate(nil, [], Factbase.new)
    begin
      fb = Factbase::CachedFactbase.new(Factbase.new)
      fb.insert.foo = 'bar'
      fb.insert.foo = 'baz'
      assert_equal(['bar'], fb.query('(foo_is_bar)').each.map { |f| f['foo'].first })
    ensure
      Factbase::Term.new(:undef, [:foo_is_bar]).evaluate(nil, [], Factbase.new)
    end
  end

  def test_queries_after_update_through_a_parameterized_query
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.then { |f| f.foo = 1 }
    assert_equal(0, fb.query('(gt foo 5)').each.to_a.size)
    fb.query('(eq foo $x)').each(fb, x: [1]) { |f| f.foo = 9 }
    assert_equal(1, fb.query('(gt foo 5)').each.to_a.size)
  end

  def test_write_through_a_cached_fact_invalidates_the_cache
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.x = 1
    assert_equal(1, fb.query('(exists x)').each.to_a.size)
    assert_equal(0, fb.query('(exists y)').each.to_a.size)
    fb.query('(exists x)').each { |g| g.y = 2 }
    assert_equal(1, fb.query('(exists y)').each.to_a.size)
    assert_equal(1, fb.query('(exists x)').each.to_a.size)
    fb.query('(exists x)').each { |g| g.y = 3 }
    assert_equal(1, fb.query('(exists y)').each.to_a.size)
  end

  def test_queries_after_update_in_txn
    origin = Factbase.new
    fb = Factbase::CachedFactbase.new(origin)
    fb.insert.foo = 42
    fb.txn do |fbt|
      fbt.query('(exists foo)').each do |f|
        f.bar = 33
      end
    end
    refute_empty(origin.query('(exists bar)').each.to_a)
    refute_empty(fb.query('(exists bar)').each.to_a)
  end

  def test_prints_fact_correctly
    fb = Factbase::CachedFactbase.new(Factbase.new)
    f1 = fb.insert
    f1.foo = 42
    assert_equal('[ foo: [42] ]', f1.to_s)
    assert_equal('[ foo: [42] ] + {}', fb.query('(always)').each.to_a.first.to_s)
  end

  def test_fresh_fact_modification_invalidates_index
    fb = Factbase::CachedFactbase.new(Factbase.new)
    f = fb.insert
    assert_equal(1, fb.query('(not (exists bar))').each.to_a.size)
    assert_equal(0, f.all_properties.size)
    f.bar = 42
    assert_equal(0, fb.query('(not (exists bar))').each.to_a.size)
  end

  def test_fresh_fact_modification_invalidates_cache_for_one_queries
    fb = Factbase::CachedFactbase.new(Factbase.new)
    f = fb.insert
    f.value = 42
    refute_nil(fb.query('(agg (not (exists bar)) (max value))').one)
    f.bar = 42
    assert_nil(fb.query('(agg (not (exists bar)) (max value))').one)
  end

  def test_an_empty_insertion_invalidates_a_cached_query
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    query = fb.query('(always)')
    assert_equal(1, query.count)
    fb.insert
    assert_equal(2, query.count)
    assert_equal(1, fb.query('(not (exists foo))').count)
  end

  def test_insert_after_query_returns_new_facts
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    assert_equal(1, fb.query('(always)').each.to_a.size)
    fb.insert.foo = 2
    assert_equal(2, fb.query('(always)').each.to_a.size)
  end

  def test_insert_after_one_returns_new_value
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 10
    assert_equal(10, fb.query('(agg (always) (max foo))').one)
    fb.insert.foo = 20
    assert_equal(20, fb.query('(agg (always) (max foo))').one)
  end

  def test_refreshes_static_terms_when_the_same_subset_changes
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 9
    rows = [{ 'foo' => [2] }]
    query = fb.query('(count)', rows)
    term = fb.to_term('(plus 1 (count))')
    assert_equal(1, query.one)
    assert_equal(2, fb.query(term, rows).one)
    rows << { 'foo' => [3] }
    assert_equal(2, query.one)
    assert_equal(3, fb.query(term, rows).one)
    rows.clear
    assert_equal(0, query.one)
    assert_equal(2, fb.query(term).one)
  end

  def test_query_after_txn_sees_new_facts
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    assert_equal(1, fb.query('(always)').each.to_a.size)
    fb.txn do |fbt|
      fbt.insert.foo = 2
    end
    assert_equal(2, fb.query('(always)').each.to_a.size)
  end

  def test_query_after_rollback_forgets_the_facts
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 'kept'
    fb.txn do |fbt|
      fbt.insert.foo = 'ghost'
      fbt.query('(exists foo)').each.to_a
      raise(Factbase::Rollback)
    end
    assert_equal(1, fb.size)
    assert_equal(['kept'], fb.query('(exists foo)').each.to_a.map(&:foo))
  end

  def test_keeps_the_cache_after_a_txn_that_changes_nothing
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    fb.insert.foo = 1
    fb.query('(exists foo)').each.to_a
    refute_empty(cache)
    assert_equal(
      cache.dup.tap { fb.txn { |fbt| fbt.query('(eq foo 1)').each.to_a } }, cache,
      'a read-only txn dropped the cache'
    )
  end

  def test_query_after_txn_sees_modified_facts
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.foo = 1
    assert_empty(fb.query('(exists bar)').each.to_a)
    fb.txn { |fbt| fbt.query('(eq foo 1)').each { |f| f.bar = 2 } }
    assert_equal([2], fb.query('(exists bar)').each.map(&:bar))
  end

  def test_reads_a_property_named_like_a_kernel_method
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.rand = 'hello'
    assert_equal('hello', fb.query('(always)').each.to_a.first.rand)
  end

  def test_traces_every_fact
    fb = Factbase::CachedFactbase.new(Factbase.new)
    3.times { |i| fb.insert.x = i }
    assert_output("(traced (always)) -> true\n" * 3) do
      fb.query('(and (exists x) (traced (always)))').each.to_a
    end
  end

  def test_running_agg_always_count_one_repeatedly_does_not_grow_cache
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    4.times { |i| fb.insert.foo = i }
    assert_equal(4, fb.query('(agg (always) (count))').one)
    size = cache.size
    10.times do
      assert_equal(4, fb.query('(agg (always) (count))').one)
      assert_equal(size, cache.size)
    end
    assert_equal(size, cache.size)
    refute(cache.keys.any? { |k| k.is_a?(Array) && k.last == '(count)' })
  end

  def test_parameterized_agg_inside_query_does_not_grow_cache_by_maps_size
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    5.times { |i| fb.insert.foo = i }
    fb.query('(eq (agg (eq foo $foo) (count)) 1)').each.to_a
    expected = cache.size
    5.times do
      fb.query('(eq (agg (eq foo $foo) (count)) 1)').each.to_a
      assert_equal(expected, cache.size)
    end
    assert_equal(expected, cache.size)
  end

  def test_agg_with_sum_operand_does_not_cache_over_temporary_maps
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    3.times { |i| fb.insert.bar = i + 1 }
    assert_equal(6, fb.query('(agg (always) (sum bar))').one)
    refute(cache.keys.any? { |k| k.is_a?(Array) && k.last == '(sum bar)' })
  end

  def test_agg_with_max_operand_does_not_cache_over_temporary_maps
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    fb.insert.bar = 10
    fb.insert.bar = 42
    assert_equal(42, fb.query('(agg (always) (max bar))').one)
    refute(cache.keys.any? { |k| k.is_a?(Array) && k.last == '(max bar)' })
  end

  def test_traces_every_fact_on_subsequent_runs
    fb = Factbase::CachedFactbase.new(Factbase.new)
    3.times { |i| fb.insert.x = i }
    assert_output("(traced (always)) -> true\n" * 3) do
      fb.query('(and (exists x) (traced (always)))').each.to_a
    end
    assert_output("(traced (always)) -> true\n" * 3) do
      fb.query('(and (exists x) (traced (always)))').each.to_a
    end
  end

  def test_traces_query_with_term_object_on_subsequent_runs
    fb = Factbase::CachedFactbase.new(Factbase.new)
    2.times { |i| fb.insert.x = i }
    term = fb.to_term('(and (exists x) (traced (always)))')
    assert_output("(traced (always)) -> true\n" * 2) do
      fb.query(term).each.to_a
    end
    assert_output("(traced (always)) -> true\n" * 2) do
      fb.query(term).each.to_a
    end
  end

  def test_determines_cacheability_correctly
    fb = Factbase::CachedFactbase.new(Factbase.new)
    assert(fb.__send__(:cacheable?, fb.to_term('(eq x 1)')))
    assert(fb.__send__(:cacheable?, fb.to_term("(eq title 'traced')")))
    assert(fb.__send__(:cacheable?, fb.to_term('(eq traced 1)')))
    refute(fb.__send__(:cacheable?, fb.to_term('(eq x $x)')))
    refute(fb.__send__(:cacheable?, fb.to_term('(traced (always))')))
    refute(fb.__send__(:cacheable?, fb.to_term('(and (exists x) (traced (always)))')))
  end

  def test_caches_query_containing_traced_as_literal_or_property
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    fb.insert.then do |f|
      f.traced = 'yes'
      f.title = 'traced'
    end
    fb.query("(and (eq traced 'yes') (eq title 'traced'))").each.to_a
    assert(cache.key?("each #{fb.object_id} (and (eq traced 'yes') (eq title 'traced'))"))
  end

  def test_refuses_to_cache_when_traced_term_present
    cache = {}
    fb = Factbase::CachedFactbase.new(Factbase.new, cache)
    fb.insert.x = 1
    assert_output("(traced (always)) -> true\n") do
      fb.query('(and (exists x) (traced (always)))').each.to_a
    end
    refute(cache.key?("each #{fb.object_id} (and (exists x) (traced (always)))"))
  end

  def test_traces_nested_subterm_on_subsequent_runs
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.x = 1
    assert_output("(traced (eq x 1)) -> true\n") do
      fb.query('(and (always) (traced (eq x 1)))').each.to_a
    end
    assert_output("(traced (eq x 1)) -> true\n") do
      fb.query('(and (always) (traced (eq x 1)))').each.to_a
    end
  end

  def test_traces_with_block_on_subsequent_runs
    fb = Factbase::CachedFactbase.new(Factbase.new)
    fb.insert.x = 10
    total = 0
    assert_output("(traced (always)) -> true\n") do
      fb.query('(and (exists x) (traced (always)))').each { |f| total += f.x }
    end
    assert_output("(traced (always)) -> true\n") do
      fb.query('(and (exists x) (traced (always)))').each { |f| total += f.x }
    end
    assert_equal(20, total)
  end
end
