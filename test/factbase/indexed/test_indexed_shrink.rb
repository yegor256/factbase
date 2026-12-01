# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase'
require_relative '../../../lib/factbase/indexed/indexed_factbase'
require_relative '../../test__helper'

# Test of the indexes over a scoped array that gets shorter.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestIndexedShrink < Factbase::Test
  def test_reads_the_replacement_in_a_reused_scope
    %w[eq gt gte lt lte].each do |op|
      fb = Factbase::IndexedFactbase.new(Factbase.new)
      scope = [{ 'x' => [1] }, { 'x' => [3] }]
      qry = "(#{op} x 2)"
      warm = fb.query(qry, scope)
      warm.each.to_a
      scope[0] = { 'x' => [2] }
      expected = Factbase.new.query(qry, scope).each.map(&:x)
      assert_equal(expected, warm.each.map(&:x), qry)
      assert_equal(expected, fb.query(qry, scope).each.map(&:x), qry)
    end
  end

  def test_keeps_other_scope_entries_when_a_map_is_replaced
    idx = {}
    fb = Factbase::IndexedFactbase.new(Factbase.new, idx)
    left = [{ 'x' => [1] }]
    right = [{ 'x' => [2] }]
    query = fb.query('(eq x 1)', left)
    query.each.to_a
    fb.query('(eq x 2)', right).each.to_a
    keep = idx.fetch([right.object_id, 'x', :eq])
    assert_equal(1, keep.fetch(:count))
    left[0] = { 'x' => [0] }
    assert_empty(query.each.to_a)
    assert_same(keep, idx.fetch([right.object_id, 'x', :eq]))
    left << { 'x' => [1] }
    assert_equal([1], query.each.map(&:x))
  end

  def test_answers_like_the_plain_factbase_after_the_scope_shrinks
    ['(eq k 1)', '(exists k)', '(absent e)', '(one k)', '(not (eq s 0))', '(and (eq k 1) (eq s 3))'].each do |q|
      plain = Factbase.new
      fb = Factbase::IndexedFactbase.new(Factbase.new)
      [plain, fb].each do |b|
        4.times do |i|
          f = b.insert
          f.s = i
          f.k = 1
        end
      end
      mine = fb.to_enum(:each).to_a
      theirs = plain.to_enum(:each).to_a
      fb.query(q, mine).each.to_a
      mine.pop(2)
      theirs.pop(2)
      assert_equal(
        plain.query(q, theirs).each.map { |f| f['s'] },
        fb.query(q, mine).each.map { |f| f['s'] },
        "#{q} answered with facts that are no longer in the scope"
      )
    end
  end

  def test_answers_like_the_plain_factbase_after_the_scope_shrinks_by_one
    ['(eq k 1)', '(exists k)', '(absent e)', '(one k)', '(not (eq s 0))', '(and (eq k 1) (eq s 3))'].each do |q|
      plain = Factbase.new
      fb = Factbase::IndexedFactbase.new(Factbase.new)
      [plain, fb].each do |b|
        4.times do |i|
          f = b.insert
          f.s = i
          f.k = 1
        end
      end
      mine = fb.to_enum(:each).to_a
      theirs = plain.to_enum(:each).to_a
      fb.query(q, mine).each.to_a
      mine.pop
      theirs.pop
      assert_equal(
        plain.query(q, theirs).each.map { |f| f['s'] },
        fb.query(q, mine).each.map { |f| f['s'] },
        "#{q} answered with facts that are no longer in the scope after popping one"
      )
    end
  end

  def test_answers_like_the_plain_factbase_after_one_fact_deleted
    ['(eq k 1)', '(exists k)', '(absent e)', '(one k)', '(not (eq s 0))', '(and (eq k 1) (eq s 3))'].each do |q|
      plain = Factbase.new
      fb = Factbase::IndexedFactbase.new(Factbase.new)
      [plain, fb].each do |b|
        4.times do |i|
          f = b.insert
          f.s = i
          f.k = 1
        end
      end
      mine = fb.to_enum(:each).to_a
      theirs = plain.to_enum(:each).to_a
      fb.query(q, mine).each.to_a
      mine.delete_at(1)
      theirs.delete_at(1)
      assert_equal(
        plain.query(q, theirs).each.map { |f| f['s'] },
        fb.query(q, mine).each.map { |f| f['s'] },
        "#{q} answered with facts that are no longer in the scope after deleting one"
      )
    end
  end
end
