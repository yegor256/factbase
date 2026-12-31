# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../test__helper'

# Aggregates over text imported in different encodings.
class TestAggregateText < Factbase::Test
  def test_compares_text_without_changing_the_winning_values
    names = %W[Z \u0100]
    [Encoding::UTF_16LE, Encoding::UTF_32LE].each do |encoding|
      names.permutation.each do |pair|
        fb = Factbase.new
        fb.import(Marshal.dump(pair.map { |name| { 'city' => [name.encode(encoding)] } }))
        assert_equal(names.first.encode(encoding), fb.query('(min city)').one)
        assert_equal(names.last.encode(encoding), fb.query('(max city)').one)
      end
    end
  end

  def test_keeps_an_undecodable_binary_value_comparable
    fb = Factbase.new
    fb.import(Marshal.dump([{ 'city' => ["\xFF".b, 'Z'] }]))
    assert_equal("\xFF".b, fb.query('(max city)').one)
  end

  def test_reports_incomparable_amounts_in_both_orders
    operations = %w[min max]
    [10, 'pending'.encode(Encoding::UTF_16BE)].permutation.each do |values|
      fb = Factbase.new
      fb.import(Marshal.dump(values.map { |v| { 'amount' => [v] } }))
      operations.each do |op|
        error = assert_raises(Factbase::Term::Wrapped) { fb.query("(#{op} amount)").one }
        assert_kind_of(ArgumentError, error.cause)
        assert_includes(error.message, "'pending' (String)")
        assert_includes(error.message, "'10' (Integer)")
        assert_includes(error.message, "in the 'amount' property")
      end
    end
  end
end
