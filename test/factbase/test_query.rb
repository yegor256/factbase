# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../test__helper'
require 'loog'
require 'time'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/cached/cached_factbase'
require_relative '../../lib/factbase/impatient'
require_relative '../../lib/factbase/indexed/indexed_factbase'
require_relative '../../lib/factbase/inv'
require_relative '../../lib/factbase/logged'
require_relative '../../lib/factbase/pre'
require_relative '../../lib/factbase/query'
require_relative '../../lib/factbase/rules'
require_relative '../../lib/factbase/sync/sync_factbase'
require_relative '../../lib/factbase/tallied'

# Query test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestQuery < Factbase::Test
  def test_deletes_selected_facts_with_computed_properties
    [
      ['(head 1 (and (always) (as y (plus x 10))))', [2]],
      ['(sorted y (and (always) (as y (plus x 10))))', []],
      ['(head 1 (sorted y (and (always) (as y (minus 10 x)))))', [1]]
    ].each do |term, remaining|
      with_factbases do |badge, fb|
        fb.query('(always)').delete!
        (1..2).each { |x| fb.insert.x = x }
        assert_equal(2 - remaining.size, fb.query(term).delete!, "#{badge}: #{term}")
        assert_equal(remaining, fb.query('(always)').map(&:x), "#{badge}: #{term}")
        fb.query('(always)').each { |fact| assert_nil(fact['y']) }
      end
    end
  end

  def test_deletes_the_selected_identity_among_equal_maps
    first = { 'x' => [1] }
    maps = [first, { 'x' => [1] }]
    assert_equal(1, Factbase.new(maps).query('(head 1 (inverted (and (always) (as y (plus x 10)))))').delete!)
    assert_equal(1, maps.size)
    assert_same(first, maps.first)
  end

  def test_consumes_predicted_candidates_in_order_when_they_match_the_same_fact
    [false, true].each do |specific_first|
      first = { 'x' => [1] }
      specific = first.dup
      specific.instance_variable_set(:@factbase_source_map, first)
      choices = [first.dup, specific]
      choices.reverse! if specific_first
      term = Factbase::Syntax.new('(always)').to_term
      term.define_singleton_method(:predict) { |*, **| choices }
      assert_equal(specific_first ? 2 : 1, Factbase::Query.new([first, { 'x' => [1] }], term, Factbase.new).delete!)
    end
  end

  def test_keeps_candidate_inspections_linear_when_nothing_is_deleted
    assert_operator(inspections(400, deleting: false), :<=, 3 * inspections(200, deleting: false))
  end

  def test_keeps_map_inspections_linear_when_a_plain_factbase_deletes_nothing
    assert_operator(plain_inspections(400), :<=, 3 * plain_inspections(200))
  end

  def test_keeps_candidate_inspections_linear_when_a_reversed_prediction_deletes_everything
    assert_operator(
      inspections(400, deleting: true, reversed: true), :<=, 3 * inspections(200, deleting: true, reversed: true)
    )
  end

  def test_deletes_computed_selections_inside_transactions
    with_factbases do |badge, fb|
      fb.query('(always)').delete!
      (1..2).each { |x| fb.insert.x = x }
      fb.txn do |tx|
        assert_equal(1, tx.query('(head 1 (and (always) (as y (plus x 10))))').delete!, badge)
      end
      assert_equal([2], fb.query('(always)').map(&:x), badge)
    end
  end

  def test_stories
    with_factbases do |badge, fb|
      Dir[File.join(__dir__, '../../fixtures/stories/**/*.yml')].each do |fixture|
        base = File.basename(fixture)
        story = YAML.load_file(fixture)
        2.times do
          fb.query('(always)').delete!
          story['facts'].each do |y|
            f = fb.insert
            y.each do |k, vv|
              vv = [vv] unless vv.is_a?(Array)
              vv.each do |v|
                f.__send__(:"#{k}=", v)
              end
            end
          end
          story['queries'].each do |q|
            qry = q['query']
            if q['size']
              size = q['size']
              assert_equal(size, fb.query(qry).each.to_a.size, "#{base}: #{qry} at #{badge}")
              fb.txn do |fbt|
                facts = fbt.query(qry).each.to_a
                assert_equal(size, facts.size, "#{base}: #{qry} at #{badge} (in txn)")
                facts.each do |fact|
                  refute_empty(fact.all_properties)
                  refute_nil(fact.to_s)
                end
              end
            else
              ret = q['one']
              assert_equal(ret, fb.query(qry).one, "#{base}: #{qry} at #{badge}")
              fb.txn do |fbt|
                assert_equal(ret, fbt.query(qry).one, "#{base}: #{qry} at #{badge} (in txn)")
              end
            end
          end
        end
      end
    end
  end

  def test_refuses_params_in_place_of_the_factbase
    fb = Factbase.new
    fb.insert.foo = 42
    assert_includes(
      assert_raises(ArgumentError) { fb.query('(eq foo $bar)').each(bar: [42]).to_a }.message,
      'not a Hash'
    )
    assert_includes(
      assert_raises(ArgumentError) { fb.query('(agg (eq foo $bar) (count))').one(bar: [42]) }.message,
      'not a Hash'
    )
  end

  def test_simple_parsing
    maps = []
    maps << { 'foo' => [42] }
    q = Factbase::Query.new(maps, '(eq foo 42)', Factbase.new)
    assert_equal(
      1,
      q.each do |f|
        assert_equal(42, f.foo)
      end
    )
  end

  def test_retrieves_all_facts
    maps = []
    maps << { 'first' => 'first' }
    maps << { 'second' => 'second' }
    maps << { 'third' => 'third' }
    assert_equal(3, Factbase::Query.new(maps, '(always)', Factbase.new).count)
  end

  def test_complex_parsing
    queries = {
      '(eq num 444)' => 0,
      '(eq hi 4)' => 1,
      '(eq time 0)' => 0,
      '(gt num 60)' => 1,
      '(gt hi 3)' => 1,
      "(and (lt pi 100) \n\n (gt num 1000))" => 0,
      '(exists pi)' => 1,
      '(eq pi +3.14)' => 1,
      '(not (exists hello))' => 3,
      '(eq "Integer" (type num))' => 2,
      '(eq "Integer" (type hi))' => 1,
      '(when (eq num 0) (exists time))' => 2,
      '(when (unique num) (or (eq num 0) (eq num 42)))' => 3,
      '(unique num)' => 2,
      '(unique name)' => 2,
      '(unique pi)' => 1,
      '(many num)' => 1,
      '(one num)' => 2,
      '(nil (agg (exists hello) (min num)))' => 3,
      '(gt num (minus 1 (either (at 0 (prev num)) 0)))' => 3,
      '(and (not (many num)) (eq num (plus 21 +21)))' => 1,
      '(and (not (many num)) (eq num (minus -100 -142)))' => 1,
      '(and (one num) (eq num (times 7 6)))' => 1,
      '(and (one pi) (eq pi (div -6.28 -2)))' => 1,
      '(gt (size num) 2)' => 1,
      '(matches name "^[a-z]+$")' => 1,
      '(matches nome "^Walter$")' => 1,
      '(lt (size num) 2)' => 2,
      '(eq (size _hello) 0)' => 3,
      '(eq num pi)' => 0,
      '(absent time)' => 2,
      '(eq pi (agg (eq num 0) (sum pi)))' => 1,
      '(eq num (agg (exists oops) (count)))' => 2,
      '(lt num (agg (eq num 0) (max pi)))' => 2,
      '(eq time (min time))' => 1,
      '(and (absent time) (exists pi))' => 1,
      "(and (exists time) (not (\t\texists pi)))" => 1,
      '(undef something)' => 3,
      "(or (eq num +66) (lt time #{(Time.now - 200).utc.iso8601}))" => 1,
      '(eq 3 (agg (eq num $num) (count)))' => 1,
      '(and (eq num 42) (not (empty (eq name "Jeff"))))' => 2,
      '(and (eq num 42) (empty (eq x $name)))' => 2,
      '(and (eq num 42) (not (empty (eq name $name))))' => 2
    }
    maps = [
      { 'num' => [42], 'name' => ['Jeff'] },
      { 'num' => [42, 66, 0], 'pi' => [3.14], 'name' => ['peter'] },
      { 'num' => [0], 'time' => [Time.now - 100], 'hi' => [4], 'nome' => ['Walter'] }
    ]
    3.times do |cycle|
      with_factbases(maps) do |badge, fb|
        queries.each do |q, r|
          assert_equal(r, fb.query(q).each.to_a.size, "#{q} in #{badge} (cycle ##{cycle})")
          fb.txn do |fbt|
            assert_equal(r, fbt.query(q).each.to_a.size, "#{q} in #{badge} (txn, cycle ##{cycle})")
          end
        end
      end
    end
  end

  def test_simple_parsing_with_time
    maps = []
    now = Time.now.utc
    maps << { 'foo' => [now] }
    assert_equal(1, Factbase::Query.new(maps, "(eq foo #{now.iso8601})", Factbase.new).each.to_a.size)
  end

  def test_simple_deleting
    maps = [{ 'foo' => [42] }, { 'bar' => [4, 5] }, { 'bar' => [5] }]
    assert_equal(2, Factbase::Query.new(maps, '(eq bar 5)', Factbase.new).delete!)
    assert_equal(1, maps.size)
  end

  def test_deletes_only_the_head
    maps = [{ 'foo' => [0] }, { 'foo' => [1] }, { 'foo' => [2] }, { 'foo' => [3] }, { 'foo' => [4] }]
    assert_equal(2, Factbase::Query.new(maps, '(head 2 (exists foo))', Factbase.new).delete!)
    assert_equal([[2], [3], [4]], maps.map { |m| m['foo'] })
  end

  def test_delete_by_id
    maps = [
      { '_id' => [1], 'fruit' => ['orange'] },
      { '_id' => [2], 'fruit' => ['apple'] },
      { '_id' => [3], 'fruit' => ['pear'] }
    ]
    assert_equal(1, Factbase::Query.new(maps, '(eq fruit "apple")', Factbase.new).delete!)
    assert_equal(2, maps.size)
  end

  def test_reading_one
    maps = [{ 'foo' => [42], 'hello' => [4] }, { 'bar' => [4, 5] }]
    with_factbases(maps) do |badge, fb|
      {
        '(agg (and (eq foo 42) (eq hello $v)) (min foo))' => 42,
        '(agg (or (eq foo 42) (eq bar 4)) (min foo))' => 42,
        '(agg (exists foo) (first foo))' => [42],
        '(agg (exists z) (first z))' => nil,
        '(agg (always) (count))' => 2,
        '(agg (eq bar $v) (count))' => 1,
        '(agg (eq foo 42) (min foo))' => 42,
        '(agg (and (eq foo 42)) (min foo))' => 42,
        '(agg (eq z 40) (count))' => 0
      }.each do |q, expected|
        result = fb.query(q).one(fb, 'v' => 4)
        if expected.nil?
          assert_nil(result, "#{q} -> nil in #{badge}")
        else
          assert_equal(expected, result, "#{q} -> #{expected} in #{badge}")
        end
      end
    end
  end

  def test_compare_time_with_the_past
    q = Factbase::Query.new([{ 'time' => Time.now }], '(gt time \'2024-03-23T03:21:43Z\')', Factbase.new)
    assert_raises(StandardError, 'comparison of Time with String failed') do
      q.each.next
    end
  end

  def test_deleting_nothing
    maps = [{ 'foo' => [42] }, { 'bar' => [4, 5] }, { 'bar' => [5] }]
    with_factbases(maps) do |badge, fb|
      q = fb.query('(never)')
      assert_equal(0, q.delete!, "#{q} in #{badge}")
      assert_equal(3, maps.size, "#{q} in #{badge}")
    end
  end

  def test_finds_with_substitution
    maps = [{ 'foo' => [42] }, { 'bar' => [7] }, { 'foo' => [666] }]
    with_factbases(maps) do |badge, fb|
      assert_equal(0, fb.query('(eq 2 (agg (eq foo $foo) (count)))').each.to_a.size, "with #{badge}")
      fb.txn do |fbt|
        assert_equal(0, fbt.query('(eq 2 (agg (eq foo $foo) (count)))').each.to_a.size, "with #{badge} (txn)")
      end
    end
  end

  def test_scans_and_inserts
    with_factbases do |_, fb|
      fb.insert.foo = 42
      before = fb.size
      more = 0
      fb.query('(exists foo)').each do |f|
        fb.insert.bar = f.foo
        more += 1
      end
      assert_equal(before + more, fb.size, "before was #{before}")
    end
  end

  def test_scans_and_inserts_in_txn
    with_factbases do |_, fb|
      fb.insert.foo = 42
      before = fb.size
      more = 0
      fb.query('(exists foo)').each do |f|
        fb.txn do |fbt|
          fbt.insert.bar = f.foo
          more += 1
        end
      end
      assert_equal(before + more, fb.size, "before was #{before}")
    end
  end

  def test_scans_and_inserts_in_queried_txn
    with_factbases do |_, fb|
      fb.insert.foo = 42
      before = fb.size
      more = 0
      fb.txn do |fbt|
        fbt.query('(exists foo)').each do |f|
          fbt.insert.bar = f.foo
          more += 1
        end
      end
      assert_equal(before + more, fb.size, "before was #{before}")
    end
  end

  def test_scans_and_appends_in_queried_txn
    with_factbases do |badge, fb|
      fb.insert.foo = 42
      fb.txn do |fbt|
        fbt.query('(exists foo)').each do |f|
          f.bar = 33
        end
        refute_empty(fbt.query('(exists bar)').each.to_a, "in #{badge}")
      end
      refute_empty(fb.query('(exists bar)').each.to_a, "in #{badge}")
      assert_empty(fb.query('(and (exists foo) (not (exists bar)))').each.to_a, "in #{badge}")
    end
  end

  def test_turns_query_to_string
    with_factbases do |badge, fb|
      assert_equal('(always)', fb.query('(always)').to_s, "Fails with #{badge}")
    end
  end

  def test_to_array
    maps = []
    maps << { 'foo' => [42] }
    assert_equal(1, Factbase::Query.new(maps, '(eq foo 42)', Factbase.new).each.to_a.size)
  end

  def test_returns_int
    maps = []
    maps << { 'foo' => [1] }
    assert_equal(1, Factbase::Query.new(maps, '(eq foo 1)', Factbase.new).each(&:to_s))
  end

  def test_with_aliases
    maps = []
    maps << { 'foo' => [42] }
    assert_equal(45, Factbase::Query.new(maps, '(as bar (plus foo 3))', Factbase.new).each.to_a[0].bar)
    assert_equal(1, maps[0].size)
  end

  def test_with_params
    maps = [{ 'foo' => [42] }, { 'foo' => [17] }]
    found = 0
    Factbase::Query.new(maps, '(eq foo $bar)', Factbase.new).each(Factbase.new, bar: [42]) do
      found += 1
    end
    assert_equal(1, found)
    assert_equal(1, Factbase::Query.new(maps, '(eq foo $bar)', Factbase.new).each(Factbase.new, bar: [42]).to_a.size)
    assert_equal(0, Factbase::Query.new(maps, '(eq foo $bar)', Factbase.new).each(Factbase.new, bar: [555]).to_a.size)
  end

  def test_with_a_digit_in_the_param_name
    assert_equal(
      1,
      Factbase::Query.new(
        [{ 'foo' => [42] }, { 'foo' => [17] }], '(eq foo $bar2)', Factbase.new
      ).each(Factbase.new, bar2: [42]).to_a.size
    )
  end

  def test_with_nil_alias
    assert_nil(Factbase::Query.new([{ 'foo' => [42] }], '(as bar (plus xxx 3))', Factbase.new).each.to_a[0]['bar'])
  end

  def test_get_all_properties
    assert_includes(
      Factbase::Query.new([{ 'foo' => [42] }], '(always)', Factbase.new).each.to_a[0].all_properties,
      'foo'
    )
  end

  # This test ensures that the number of objects allocated during a transaction
  def test_txn_performance_degradation
    max_growth = 30
    size = 1000
    maps = (0..1000).map { |_i| { 'foo' => [rand(size)], 'bar' => [rand(size)], 'xyz' => [rand(size)] } }
    with_factbases(maps) do |badge, fb|
      (1..10).each do |x|
        fb.query("(and (eq foo #{x}) (eq bar #{x}) (eq xyz #{x}))").each.to_a
      end
      snapshots = [GC.stat(:total_allocated_objects)]
      (1..10).each do |x|
        fb.txn { |fbt| fbt.query("(and (eq foo #{x}) (eq bar #{x}) (eq xyz #{x}))").each.to_a }
        snapshots << GC.stat(:total_allocated_objects)
      end
      stats = snapshots.each_cons(2).map { |a, b| b - a }
      half = stats.size / 2
      growth = (((stats.last(half).sum / Float(half)) / (stats.first(half).sum / Float(half)) * 100) - 100).round(2)
      assert_operator(max_growth, :>, growth, "#{badge}. Growth #{growth}% Max #{max_growth}%. Total objects: #{stats}")
    end
  end

  def test_deletes_without_touching_survivors
    fb = Factbase.new
    %w[a b].each { |v| fb.insert.foo = v }
    assert_equal(1, fb.query("(and (as marked 42) (eq foo 'a'))").delete!)
    assert_equal([nil], fb.each.to_a.map { |f| f['marked'] })
  end

  def test_searches_twice_with_the_same_query
    fb = Factbase.new
    %w[a a b].each { |v| fb.insert.foo = v }
    q = fb.query('(unique foo)')
    q.each.to_a
    assert_equal(
      [['a'], ['b']], q.each.to_a.map { |f| f['foo'] },
      'the second search does not find what the first one found'
    )
  end

  def test_searches_twice_with_unique_nested_in_and
    fb = Factbase.new
    [10, 10, 20, 20, 30].each { |v| fb.insert.k = v }
    q = fb.query('(and (exists k) (unique k))')
    first = q.each.to_a.map { |f| f['k'] }
    assert_equal([[10], [20], [30]], first)
    assert_equal(
      first,
      q.each.to_a.map { |f| f['k'] },
      'nested unique inside and did not yield same facts on second run'
    )
  end

  def test_searches_twice_with_unique_nested_in_or
    fb = Factbase.new
    [['a', 1], ['a', 2], ['b', 1], ['b', 2]].each do |x, y|
      f = fb.insert
      f.x = x
      f.y = y
    end
    q = fb.query('(or (eq y 99) (unique x))')
    first = q.each.to_a.map { |f| [f['x'], f['y']] }
    assert_equal([[['a'], [1]], [['b'], [1]]], first)
    assert_equal(
      first,
      q.each.to_a.map { |f| [f['x'], f['y']] },
      'nested unique inside or did not yield same facts on second run'
    )
  end

  def test_searches_twice_with_unique_nested_in_not
    fb = Factbase.new
    %w[m m n o o].each { |v| fb.insert.k = v }
    q = fb.query('(and (exists k) (not (unique k)))')
    first = q.each.to_a.map { |f| f['k'] }
    assert_equal([['m'], ['o']], first)
    assert_equal(
      first,
      q.each.to_a.map { |f| f['k'] },
      'nested unique inside not did not yield same facts on second run'
    )
  end

  def test_searches_twice_with_unique_in_deep_nesting
    fb = Factbase.new
    [1, 1, 2, 3, 3].each { |v| fb.insert.val = v }
    q = fb.query('(and (exists val) (or (eq val 2) (not (not (unique val)))))')
    first = q.each.to_a.map { |f| f['val'] }
    assert_equal([[1], [2], [3]], first)
    assert_equal(
      first,
      q.each.to_a.map { |f| f['val'] },
      'deeply nested unique did not yield same facts on second run'
    )
  end

  def test_searches_twice_with_multiple_nested_uniques
    fb = Factbase.new
    [[1, 'a'], [1, 'b'], [2, 'a'], [2, 'b']].each do |num, tag|
      f = fb.insert
      f.num = num
      f.tag = tag
    end
    q = fb.query('(and (unique num) (or (eq tag "z") (unique tag)))')
    first = q.each.to_a.map { |f| [f['num'], f['tag']] }
    assert_equal([[[1], ['a']]], first)
    assert_equal(
      first,
      q.each.to_a.map { |f| [f['num'], f['tag']] },
      'multiple nested uniques did not yield same facts on second run'
    )
  end

  def test_deletes_after_searching_with_the_same_query
    fb = Factbase.new
    %w[a a b].each { |v| fb.insert.foo = v }
    q = fb.query('(unique foo)')
    q.each.to_a
    assert_equal(2, q.delete!, 'the facts found by the search are not deleted after it')
  end

  def test_deletes_exactly_what_each_yields
    fb = Factbase.new
    %w[a a b].each { |v| fb.insert.foo = v }
    assert_equal(2, fb.query('(unique foo)').delete!)
    assert_equal([['a']], fb.each.to_a.map { |f| f['foo'] })
  end

  def test_deletes_facts_of_equal_content
    fb = Factbase.new
    2.times { fb.insert.foo = 7 }
    assert_equal(2, fb.query('(eq foo 7)').delete!)
    assert_equal(0, fb.size)
  end

  def test_deletes_by_agg_over_all_facts
    fb = Factbase.new
    [['trip', 20], ['food', 3], ['food', 3], ['food', 3]].each do |c, v|
      f = fb.insert
      f.cat = c
      f.cost = v
    end
    assert_equal(1, fb.query('(gt (agg (eq cat $cat) (sum cost)) 10)').delete!)
    assert_equal(3, fb.size)
  end

  def test_sum_counts_every_value_of_a_fact
    fb = Factbase.new
    f = fb.insert
    [10, 20, 30].each { |v| f.cost = v }
    fb.insert.cost = 5
    assert_equal(65, fb.query('(agg (always) (sum cost))').one)
  end

  def test_error_names_the_term_not_the_object
    q = Factbase.new.query('(eq what "issue")')
    q.instance_variable_get(:@term).define_singleton_method(:evaluate) { |*| Object.new }
    assert_equal(
      "Incorrect type Object returned by (eq what 'issue')",
      assert_raises(StandardError) { q.one }.message
    )
  end

  def test_one_accepts_boolean_terms
    fb = Factbase.new
    fb.insert.what = 'issue'
    refute(fb.query('(eq what "issue")').one)
  end

  def test_deletes_the_fact_it_selects_when_another_differs_only_by_float
    fb = Factbase.new
    fb.insert.x = 1
    fb.insert.x = 1.0
    assert_equal([Float], fb.query('(head 1 (inverted (always)))').each.map { |f| f.x.class })
    assert_equal(1, fb.query('(head 1 (inverted (always)))').delete!)
    assert_equal([Integer], fb.query('(always)').each.map { |f| f.x.class }, 'the fact with 1 was deleted instead')
  end

  def test_each_refuses_integer_term
    fb = Factbase.new
    fb.insert.x = 42
    assert_match(
      /\AUnexpected evaluation result of type Integer, must be Boolean at \(plus x 1\)\z/,
      assert_raises(ArgumentError) { fb.query('(plus x 1)').each.to_a }.message
    )
  end

  def test_each_refuses_concat_term
    fb = Factbase.new
    fb.insert.x = 'hello'
    assert_match(
      /\AUnexpected evaluation result of type String, must be Boolean at \(concat x\)\z/,
      assert_raises(ArgumentError) { fb.query('(concat x)').each.to_a }.message
    )
  end

  def test_each_refuses_to_string_term
    fb = Factbase.new
    fb.insert.x = 'world'
    assert_match(
      /\AUnexpected evaluation result of type String, must be Boolean at \(to_string x\)\z/,
      assert_raises(ArgumentError) { fb.query('(to_string x)').each.to_a }.message
    )
  end

  def test_each_refuses_float_term
    fb = Factbase.new
    fb.insert.x = 3.14
    assert_match(
      /\AUnexpected evaluation result of type Float, must be Boolean at \(to_float x\)\z/,
      assert_raises(ArgumentError) { fb.query('(to_float x)').each.to_a }.message
    )
  end

  def test_each_refuses_array_term
    fb = Factbase.new
    fb.insert.x = 42
    assert_match(
      /\AUnexpected evaluation result of type Array, must be Boolean at \(first x\)\z/,
      assert_raises(ArgumentError) { fb.query('(first x)').each.to_a }.message
    )
  end

  def test_each_refuses_nil_term
    fb = Factbase.new
    fb.insert.x = 42
    assert_match(
      /\AUnexpected evaluation result of type NilClass, must be Boolean at \(prev x\)\z/,
      assert_raises(ArgumentError) { fb.query('(prev x)').each.to_a }.message
    )
  end

  def test_each_refuses_nil_for_missing_property
    fb = Factbase.new
    fb.insert.x = 42
    assert_match(
      /\AUnexpected evaluation result of type NilClass, must be Boolean at \(first missing\)\z/,
      assert_raises(ArgumentError) { fb.query('(first missing)').each.to_a }.message
    )
  end

  def test_each_with_block_refuses_non_boolean_term
    fb = Factbase.new
    fb.insert.x = 42
    assert_match(
      /\AUnexpected evaluation result of type Integer, must be Boolean at \(plus x 1\)\z/,
      assert_raises(ArgumentError) { fb.query('(plus x 1)').each { |f| f } }.message
    )
  end

  private

  def inspections(size, deleting:, reversed: false)
    maps = Array.new(size) { |i| { 'x' => [i] } }
    count = 0
    choices =
      maps.map do |map|
        candidate = map.dup
        candidate.instance_variable_set(:@factbase_source_map, map)
        candidate.define_singleton_method(:instance_variable_get) do |name|
          count += 1 if name == :@factbase_source_map
          super(name)
        end
        candidate
      end
    choices.reverse! if reversed
    term = Factbase::Syntax.new(deleting ? '(always)' : '(never)').to_term
    term.define_singleton_method(:predict) { |*, **| choices }
    Factbase::Query.new(maps, term, Factbase.new).delete!
    assert_equal(deleting ? 0 : size, maps.size)
    count
  end

  def plain_inspections(size)
    count = 0
    assert_equal(
      0,
      Factbase.new(
        Array.new(size) do |i|
          { 'i' => [i] }.tap do |map|
            map.define_singleton_method(:instance_variable_get) do |name|
              count += 1 if name == :@factbase_source_map
              super(name)
            end
          end
        end
      ).query('(lt i 0)').delete!
    )
    count
  end

  def with_factbases(maps = [], &)
    {
      'plain' => Factbase.new(maps),
      'plain+impatient' => Factbase::Impatient.new(Factbase.new(maps)),
      'pre+plain' => Factbase::Pre.new(Factbase.new(maps)) { |_| true },
      'rules+plain' => Factbase::Rules.new(Factbase.new(maps), '(always)'),
      'inv+plain' => Factbase::Inv.new(Factbase.new(maps)) { |_, _| true },
      'sync+plain' => Factbase::SyncFactbase.new(Factbase.new(maps)),
      'tallied+plain' => Factbase::Tallied.new(Factbase.new(maps)),
      'indexed+plain' => Factbase::IndexedFactbase.new(Factbase.new(maps)),
      'indexed+logged+plain' => Factbase::IndexedFactbase.new(Factbase::Logged.new(Factbase.new(maps), Loog::NULL)),
      'cached+plain' => Factbase::CachedFactbase.new(Factbase.new(maps)),
      'cached+logged+plain' => Factbase::CachedFactbase.new(Factbase::Logged.new(Factbase.new(maps), Loog::NULL)),
      'logged+plain' => Factbase::Logged.new(Factbase.new(maps), Loog::NULL),
      'indexed+cached+plain' => Factbase::IndexedFactbase.new(Factbase::CachedFactbase.new(Factbase.new(maps))),
      'indexed+cached+rules+plain' => Factbase::IndexedFactbase.new(
        Factbase::CachedFactbase.new(
          Factbase::Rules.new(
            Factbase.new(maps),
            '(always)',
            uid: '_id'
          )
        )
      ),
      'cached+indexed+plain' => Factbase::CachedFactbase.new(Factbase::IndexedFactbase.new(Factbase.new(maps))),
      'indexed+indexed+plain' => Factbase::IndexedFactbase.new(Factbase::IndexedFactbase.new(Factbase.new(maps))),
      'cached+cached+cached+plain' => Factbase::CachedFactbase.new(
        Factbase::CachedFactbase.new(
          Factbase::CachedFactbase.new(
            Factbase.new(maps)
          )
        )
      ),
      'tallied+pre+rules+inv+plain' => Factbase::Tallied.new(
        Factbase::Pre.new(
          Factbase::Rules.new(
            Factbase::Inv.new(
              Factbase.new(maps)
            ) { |_, _| true },
            '(always)'
          )
        ) { |_| true }
      ),
      'sync+cached+indexed+plain' => Factbase::SyncFactbase.new(
        Factbase::CachedFactbase.new(
          Factbase::IndexedFactbase.new(
            Factbase.new(maps)
          )
        )
      ),
      'sync+logged+plain' => Factbase::SyncFactbase.new(Factbase::Logged.new(Factbase.new(maps), Loog::NULL)),
      'sync+cached+indexed+logged+plain' => Factbase::SyncFactbase.new(
        Factbase::CachedFactbase.new(
          Factbase::IndexedFactbase.new(
            Factbase::Logged.new(
              Factbase.new(maps),
              Loog::NULL
            )
          )
        )
      ),
      'sync+sync+sync+plain' => Factbase::SyncFactbase.new(
        Factbase::SyncFactbase.new(
          Factbase::SyncFactbase.new(
            Factbase::SyncFactbase.new(
              Factbase.new(maps)
            )
          )
        )
      ),
      'logged+logged+logged+plain' => Factbase::SyncFactbase.new(
        Factbase::Logged.new(
          Factbase::Logged.new(
            Factbase::Logged.new(
              Factbase.new(maps),
              Loog::NULL
            ),
            Loog::NULL
          ),
          Loog::NULL
        )
      ),
      'all+plain' => Factbase::Tallied.new(
        Factbase::Pre.new(
          Factbase::Rules.new(
            Factbase::Inv.new(
              Factbase::SyncFactbase.new(
                Factbase::CachedFactbase.new(
                  Factbase::IndexedFactbase.new(
                    Factbase::Logged.new(
                      Factbase.new(maps),
                      Loog::NULL
                    )
                  )
                )
              )
            ) { |_, _| true },
            '(always)'
          )
        ) { |_| true }
      )
    }.each(&)
  end
end
