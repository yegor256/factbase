# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase'
require_relative '../../lib/factbase/indexed/indexed_factbase'
require_relative '../../lib/factbase/pre'
require_relative '../../lib/factbase/rules'

require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestRules < Factbase::Test
  def test_renders_the_same_failed_fact_inside_and_outside_a_transaction
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    message = 'The fact doesn\'t match the "(exists foo)" rule: [ bar: [1] ]'
    assert_equal(message, assert_raises(ArgumentError) { fb.insert.bar = 1 }.message)
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    assert_equal(message, assert_raises(ArgumentError) { fb.txn { |txn| txn.insert.bar = 1 } }.message)
  end

  def test_renders_existing_and_proposed_values_in_a_query_failure
    base = Factbase.new
    base.insert.foo = 1
    fb = Factbase::Rules.new(base, '(one foo)')
    assert_includes(
      assert_raises(ArgumentError) { fb.query('(always)').each { |fact| fact.foo = 2 } }.message,
      '[ foo: [1, 2] ]'
    )
    assert_equal([1], base.query('(always)').first['foo'])
  end

  def test_omits_query_parameters_from_the_failed_fact
    base = Factbase.new
    base.insert.foo = 1
    fb = Factbase::Rules.new(base, '(one foo)')
    assert_includes(
      assert_raises(ArgumentError) do
        fb.query('(eq foo $expected)').each(fb, expected: 1) { |fact| fact.foo = 2 }
      end.message,
      '[ foo: [1, 2] ]'
    )
  end

  def test_simple_checking
    fb = Factbase::Rules.new(Factbase.new, '(when (exists first) (exists second))')
    f1 = fb.insert
    f1.second = 2
    f1.first = 1
    f2 = fb.insert
    assert_raises(StandardError) do
      f2.first = 1
    end
  end

  def test_check_with_id
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)', uid: 'id')
    fb.txn do |fbt|
      f = fbt.insert
      f.id = 1
      f.foo = 42
    end
    assert_equal([42], fb.query('(eq id 1)').each.map(&:foo))
    assert_raises(ArgumentError) { fb.txn { |fbt| fbt.insert.id = 2 } }
    assert_equal([1], fb.query('(always)').each.map(&:id))
  end

  def test_refuses_fact_without_uid_that_breaks_rule
    fb = Factbase::Rules.new(Factbase.new, '(exists name)', uid: '_id')
    assert_raises(ArgumentError) do
      fb.txn do |fbt|
        fbt.insert.bar = 1
      end
    end
    assert_equal(0, fb.size)
  end

  def test_commits_fact_with_uid_and_rule_property
    fb = Factbase::Rules.new(Factbase.new, '(exists name)', uid: '_id')
    fb.txn do |fbt|
      f = fbt.insert
      f._id = 1
      f.name = 'test'
    end
    assert_equal(1, fb.size)
  end

  def test_keeps_checking_after_a_rollback
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    fb.txn do |fbt|
      fbt.insert.foo = 42
      raise(Factbase::Rollback)
    end
    assert_raises(StandardError) do
      fb.insert.bar = 1
    end
  end

  def test_keeps_checking_after_a_failed_transaction
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    assert_raises(StandardError) do
      fb.txn do |fbt|
        fbt.insert.foo = 42
        raise(StandardError, 'boom')
      end
    end
    assert_raises(StandardError) do
      fb.insert.bar = 1
    end
  end

  def test_to_string
    f = Factbase::Rules.new(Factbase.new, '(when (exists a) (exists b))').insert
    f.foo = 42
    s = f.to_s
    assert_predicate(s.length, :positive?, s)
    assert_equal('[ foo: [42] ]', s)
  end

  def test_query_one
    fb = Factbase::Rules.new(Factbase.new, '(always)')
    fb.insert.foo = 42
    assert_equal(1, fb.query('(agg (eq foo $v) (count))').one(Factbase.new, v: 42))
  end

  def test_check_only_when_txn_is_closed
    fb = Factbase::Rules.new(Factbase.new, '(when (exists a) (exists b))')
    ok = false
    assert_raises(StandardError) do
      fb.txn do |fbt|
        f = fbt.insert
        f.a = 1
        f.c = 2
        ok = true
      end
    end
    assert(ok)
  end

  def test_rollback_on_violation
    fb = Factbase::Rules.new(Factbase.new, '(when (exists a) (exists b))')
    assert_raises(StandardError) do
      fb.txn do |fbt|
        f = fbt.insert
        f.a = 1
        f.c = 2
      end
    end
    assert_equal(0, fb.size)
  end

  def test_checks_rules_when_txn_throws_commit
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    assert_raises(ArgumentError) do
      fb.txn do |fbt|
        fbt.insert.bar = 1
        throw(:commit)
      end
    end
    assert_equal(0, fb.size)
  end

  def test_defends_against_id_duplicates
    fb = Factbase::Rules.new(Factbase.new, '(always)', uid: 'id')
    assert_raises(StandardError) do
      fb.txn do |fbt|
        fbt.insert.then do |f|
          f.id = 1
          f.id = 2
        end
      end
    end
  end

  def test_fails_if_id_duplicates_are_there_already
    fb = Factbase::Rules.new(Factbase.new, '(always)', uid: 'id')
    fb.insert.then do |f|
      f.id = 1
      f.id = 2
    end
    assert_raises(StandardError) do
      fb.txn do |fbt|
        fbt.insert.then do |f|
          f.foo = 42
        end
      end
    end
  end

  def test_defends_against_id_duplicates_after_a_deletion
    base = Factbase.new
    base.insert.then do |f|
      f.id = 1
      f.id = 2
    end
    base.insert.id = 3
    rules = Factbase::Rules.new(base, '(always)', uid: 'id')
    assert_raises(ArgumentError) do
      rules.txn { |tx| tx.query('(eq id 3)').delete! }
    end
    assert_equal(2, base.size)
  end

  def test_in_combination_with_pre
    fb = Factbase::Rules.new(Factbase.new, '(when (exists a) (exists b))')
    fb =
      Factbase::Pre.new(fb) do |f|
        f.hello = 42
      end
    ok = false
    assert_raises(StandardError) do
      fb.txn do |fbt|
        f = fbt.insert
        f.a = 1
        f.c = 2
        ok = true
      end
    end
    assert(ok)
    assert_equal(0, fb.query('(eq hello $v)').each(fb, 'v' => [42]).to_a.size)
  end

  def test_error_message_includes_expression
    f = Factbase::Rules.new(Factbase.new, '(exists foo)').insert
    ex =
      assert_raises(StandardError) do
        f.bar = 42
      end
    assert_includes(ex.message, '(exists foo)', 'Error message should include the rule expression')
    refute_includes(ex.message, 'nil', 'Error message should not contain "nil"')
  end

  def test_rejects_non_boolean_rule_results_before_writing
    ['(either false true)', '(plus 1 2)'].each do |expression|
      base = Factbase.new
      base.insert.x = 2
      rules = Factbase::Rules.new(base, expression)
      assert_includes(
        assert_raises(ArgumentError) { rules.query('(always)').each { |fact| fact.y = 1 } }.message,
        'must be Boolean'
      )
      assert_nil(base.query('(always)').each.first['y'])
    end
  end

  def test_keeps_uid_tracking_after_a_nested_transaction_is_refused
    base = Factbase.new
    rules = Factbase::Rules.new(base, '(exists foo)', uid: 'id')
    assert_raises(ArgumentError) do
      rules.txn do |tx|
        valid = tx.insert
        valid.id = 1
        valid.foo = 1
        assert_raises(StandardError) { tx.txn { flunk('nested transaction entered') } }
        invalid = tx.insert
        invalid.id = 2
        invalid.bar = 1
      end
    end
    assert_equal(0, base.size)
    assert_raises(ArgumentError) { rules.insert.bar = 1 }
  end

  def test_direct_delete_cannot_orphan_a_child
    base = Factbase.new
    base.insert.id = 1
    child = base.insert
    child.id = 2
    child.parent = 1
    base.query(%q{(defn has_parent_row "fb.each.any? { |m| m.fetch('id').include?(fact.parent) }")}).one
    rules = Factbase::Rules.new(base, '(when (exists parent) (has_parent_row))')
    assert_raises(ArgumentError) { rules.query('(eq id 1)').delete! }
    assert_equal([1, 2], base.query('(always)').each.map(&:id))
    assert_equal(1, rules.query('(eq id 2)').delete!)
    assert_equal(1, base.size)
  ensure
    Factbase.new.query('(undef has_parent_row)').one
  end

  def test_direct_delete_checks_aggregates_over_the_remaining_rows
    base = Factbase.new
    [1, 2, 3].each { |id| base.insert.id = id }
    rules = Factbase::Rules.new(base, '(gte (agg (always) (count)) 2)')
    assert_equal(1, rules.query('(eq id 2)').delete!)
    assert_raises(ArgumentError) { rules.query('(eq id 3)').delete! }
    assert_equal([1, 3], base.query('(always)').each.map(&:id))
  end

  def test_direct_indexed_delete_checks_the_result_before_recording_churn
    base = Factbase.new
    [1, 2].each { |id| base.insert.id = id }
    tally = Factbase::Tallied.new(Factbase::IndexedFactbase.new(base))
    base.query('(defn keep_pair "fb.size >= 2")').one
    rules = Factbase::Rules.new(tally, '(keep_pair)', uid: 'id')
    assert_equal(1, rules.query('(eq id 1)').each.count)
    assert_raises(ArgumentError) { rules.query('(eq id 1)').delete! }
    assert_equal(1, rules.query('(eq id 1)').each.count)
    assert_equal(0, tally.churn.deleted)
  ensure
    Factbase.new.query('(undef keep_pair)').one
  end

  def test_direct_delete_preserves_the_position_of_a_repeated_row
    first = { 'id' => [1] }
    maps = [first, { 'id' => [2] }, first]
    rules = Factbase::Rules.new(Factbase.new(maps), '(exists id)')
    assert_equal(2, rules.query('(unique id)').delete!)
    assert_equal(1, maps.size)
    assert_same(first, maps.first)
    assert_equal(0, rules.query('(eq id 3)').delete!)
  end

  def test_only_the_transaction_view_defers_a_deletion
    base = Factbase.new
    [1, 2, 3].each { |id| base.insert.id = id }
    rules = Factbase::Rules.new(base, '(gte (agg (always) (count)) 2)')
    query = nil
    rules.txn do
      assert_raises(ArgumentError) { rules.query('(gt id 1)').delete! }
      query = rules.query('(eq id 2)')
    end
    assert_equal(1, query.delete!)
    assert_equal([1, 3], base.query('(always)').each.map(&:id))
  end

  def test_transaction_can_replace_a_deleted_row_before_validation
    base = Factbase.new
    base.query('(defn replace_pair "fb.size >= 2")').one
    rules = Factbase::Rules.new(base, '(replace_pair)')
    rules.txn { |tx| [1, 2].each { |id| tx.insert.id = id } }
    rules.txn do |tx|
      assert_equal(1, tx.query('(eq id 1)').delete!)
      tx.insert.id = 3
    end
    assert_equal([2, 3], rules.query('(always)').each.map(&:id))
  ensure
    Factbase.new.query('(undef replace_pair)').one
  end

  def test_rejects_a_deletion_that_leaves_a_dangling_reference
    rule = '(when (exists parent) (gt (agg (eq id $parent) (count)) 0))'
    [nil, 'id'].each do |uid|
      base = Factbase.new
      base.insert.id = 1
      child = base.insert
      child.id = 2
      child.parent = 1
      rules = Factbase::Rules.new(base, rule, uid: uid)
      assert_raises(ArgumentError, "uid=#{uid.inspect}") do
        rules.txn { |tx| tx.query('(eq id 1)').delete! }
      end
      assert_equal([1, 2], base.query('(always)').each.map(&:id), "uid=#{uid.inspect}")
    end
  end

  def test_rejects_a_deletion_that_breaks_a_count_rule
    [nil, 'id'].each do |uid|
      base = Factbase.new
      base.insert.id = 1
      base.insert.id = 2
      rules = Factbase::Rules.new(base, '(gte (agg (always) (count)) 2)', uid: uid)
      assert_raises(ArgumentError, "uid=#{uid.inspect}") do
        rules.txn { |tx| tx.query('(eq id 1)').delete! }
      end
      assert_equal([1, 2], base.query('(always)').each.map(&:id), "uid=#{uid.inspect}")
    end
  end

  def test_insert_checks_existing_dependent_facts_even_with_uid
    base = Factbase.new
    first = base.insert
    first.id = 1
    first.capacity = 2
    base.query('(defn fits_capacity "fb.size <= fact.capacity")').one
    rules = Factbase::Rules.new(base, '(when (exists capacity) (fits_capacity))', uid: 'id')
    rules.txn { |tx| tx.insert.id = 2 }
    assert_raises(ArgumentError) { rules.txn { |tx| tx.insert.id = 3 } }
    assert_equal([1, 2], base.query('(always)').map(&:id))
  ensure
    Factbase.new.query('(undef fits_capacity)').one
  end

  def test_commits_a_deletion_with_uid_when_the_rule_still_holds
    base = Factbase.new
    base.insert.id = 1
    base.insert.id = 2
    rules = Factbase::Rules.new(base, '(exists id)', uid: 'id')
    rules.txn { |tx| tx.query('(eq id 1)').delete! }
    assert_equal([2], base.query('(always)').each.map(&:id))
  end

  def test_does_not_write_a_value_rejected_by_a_rule
    base = Factbase.new
    fact = Factbase::Rules.new(base, '(exists foo)').insert
    assert_raises(ArgumentError) { fact.bar = 42 }
    assert_nil(base.query('(always)').each.to_a.first['bar'])
  end

  def test_error_message_truncates_long_expression
    rule = '(and (exists a) (exists b) (exists c) (exists d) (exists e))'
    assert_operator(rule.length, :>, 32)
    f = Factbase::Rules.new(Factbase.new, rule).insert
    assert_includes(
      assert_raises(StandardError) { f.bar = 42 }.message,
      '...',
      'Error message should truncate long expressions'
    )
  end

  def test_error_message_does_not_truncate_expression_of_32_characters
    rule = '(exists averylongattributenamex)'
    assert_equal(32, rule.length)
    f = Factbase::Rules.new(Factbase.new, rule).insert
    message = assert_raises(StandardError) { f.bar = 42 }.message
    assert_includes(message, rule, 'Error message should contain the whole rule expression')
    refute_includes(message, '...', 'Error message should not truncate an expression of 32 characters')
  end

  def test_error_message_does_not_name_the_failed_term_for_a_non_conjunction
    f = Factbase::Rules.new(Factbase.new, '(exists foo)').insert
    message = assert_raises(StandardError) { f.bar = 42 }.message
    assert(
      message.start_with?('The fact doesn\'t match the "(exists foo)" rule'),
      "Error message should not name the failed term for a non-conjunction: #{message}"
    )
  end

  def test_error_message_names_failed_part_of_long_conjunction
    f = Factbase::Rules.new(
      Factbase.new,
      <<~RULE
        (and
          # The rule is intentionally long enough that its beginning is not useful.
          # This is how a rule read from a file normally begins.
          (always)
          (always)
          (always)
          (exists foo)
        )
      RULE
    ).insert
    message = assert_raises(StandardError) { f.bar = 42 }.message
    assert_includes(message, '(exists foo)', 'Error message should name the failed term')
    refute_includes(message, 'intentionally long enough', 'Error message should not name the header')
  end

  def test_refuses_to_import_a_fact_that_breaks_the_rule
    source = Factbase.new
    source.insert.bar = 1
    fb = Factbase::Rules.new(Factbase.new, '(exists foo)')
    assert_raises(ArgumentError) { fb.import(source.export) }
    assert_equal(0, fb.size)
    good = Factbase.new
    good.insert.foo = 1
    fb.import(good.export)
    assert_equal(1, fb.size)
  end

  def test_checks_uid_cardinality_before_importing_any_rows
    batch = Factbase.new
    batch.insert.id = 2
    invalid = batch.insert
    invalid.id = 3
    invalid.id = 4
    fb = Factbase::Rules.new(Factbase.new, '(always)', uid: 'id')
    fb.insert.id = 1
    assert_includes(assert_raises(ArgumentError) { fb.import(batch.export) }.message, 'More than one "id"')
    assert_equal([1], fb.query('(always)').map(&:id))
    valid = Factbase.new
    valid.insert.id = 5
    fb.import(valid.export)
    assert_equal([1, 5], fb.query('(always)').map(&:id))
  end

  def test_checks_a_txn_against_the_pending_factbase
    fb = Factbase.new
    fb.insert.v = 1
    fb.query('(defn rules_within_limit "fb.size <= 1")').each.to_a
    assert_raises(ArgumentError) do
      Factbase::Rules.new(fb, '(rules_within_limit)').txn { |fbt| fbt.insert.v = 2 }
    end
    assert_equal(1, fb.size)
  ensure
    Factbase.new.query('(undef rules_within_limit)').each.to_a
  end

  def test_refuses_an_import_that_the_resulting_factbase_breaks
    fb = Factbase.new
    fb.insert.v = 1
    fb.query('(defn import_within_one "fb.size <= 1")').each.to_a
    incoming = Factbase.new
    incoming.insert.v = 2
    assert_raises(ArgumentError, 'an import breaking the size rule is accepted') do
      Factbase::Rules.new(fb, '(import_within_one)').import(incoming.export)
    end
  ensure
    Factbase.new.query('(undef import_within_one)').each.to_a
  end

  def test_keeps_the_factbase_when_the_resulting_one_breaks_the_rule
    fb = Factbase.new
    fb.insert.v = 1
    fb.query('(defn import_keeps_one "fb.size <= 1")').each.to_a
    incoming = Factbase.new
    incoming.insert.v = 2
    begin
      Factbase::Rules.new(fb, '(import_keeps_one)').import(incoming.export)
    rescue ArgumentError
      nil
    end
    assert_equal(1, fb.size, 'a refused import changed the factbase')
  ensure
    Factbase.new.query('(undef import_keeps_one)').each.to_a
  end

  def test_accepts_an_import_that_the_resulting_factbase_keeps
    fb = Factbase.new
    fb.insert.v = 1
    fb.query('(defn import_within_two "fb.size <= 2")').each.to_a
    incoming = Factbase.new
    incoming.insert.v = 2
    Factbase::Rules.new(fb, '(import_within_two)').import(incoming.export)
    assert_equal(2, fb.size, 'an import keeping the size rule is refused')
  ensure
    Factbase.new.query('(undef import_within_two)').each.to_a
  end

  def test_refuses_an_import_into_an_indexed_factbase_that_breaks_the_rule
    fb = Factbase::IndexedFactbase.new(Factbase.new)
    fb.insert.v = 1
    fb.query('(defn import_indexed_one "fb.size <= 1")').each.to_a
    incoming = Factbase.new
    incoming.insert.v = 2
    assert_raises(ArgumentError, 'an import into an indexed factbase breaking the rule is accepted') do
      Factbase::Rules.new(fb, '(import_indexed_one)').import(incoming.export)
    end
  ensure
    Factbase.new.query('(undef import_indexed_one)').each.to_a
  end

  def test_checks_through_to_a_and_map_as_well
    fb = Factbase::Rules.new(Factbase.new, '(when (exists first) (exists second))')
    fb.insert.foo = 42
    assert_raises(StandardError) { fb.query('(always)').to_a.first.first = 1 }
    assert_raises(StandardError) { fb.query('(always)').map { |f| f.first = 1 } }
    assert_raises(StandardError) { fb.query('(always)').first.first = 1 }
    assert_raises(StandardError) { fb.query('(always)').take(1).first.first = 1 }
  end

  def test_checks_through_find_and_detect
    fb = Factbase::Rules.new(Factbase.new, '(when (exists first) (exists second))')
    fb.insert.foo = 42
    assert_raises(StandardError) { fb.query('(always)').find { |f| f.first = 100 } }
    assert_raises(StandardError) { fb.query('(always)').detect { |f| f.first = 200 } }
  end

  def test_checks_a_fact_inserted_in_txn_and_changed_after_commit
    fb = Factbase::Rules.new(Factbase.new, '(one x)')
    f = nil
    fb.txn do |fbt|
      f = fbt.insert
      f.x = 1
    end
    assert_raises(ArgumentError) { f.x = 2 }
    assert_equal(0, fb.query('(eq x 2)').each.to_a.size)
  end

  def test_error_message_names_failed_symbol_in_conjunction
    fb = Factbase::Rules.new(Factbase.new, '(and (exists a) active)')
    assert_includes(assert_raises(ArgumentError) { fb.insert.a = 1 }.message, 'active')
  end

  def test_error_message_names_failed_boolean_literal_in_conjunction
    fb = Factbase::Rules.new(Factbase.new, '(and (exists a) false)')
    assert_includes(assert_raises(ArgumentError) { fb.insert.a = 1 }.message, 'false')
  end
end
