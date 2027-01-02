# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'date'
require_relative 'base'
# Represents a string conversion term 'to_time'.
# This class is used to evaluate a term and return its time representation.
class Factbase::ToTime < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Time, nil] Time representation of the value, or NIL if the operand is absent
  def evaluate(fact, maps, fb)
    assert_args(1)
    vv = _values(0, fact, maps, fb)
    return if vv.nil? || vv.empty? || vv[0].nil?
    parse(vv[0])
  end

  private

  def parse(value)
    return value.dup if value.is_a?(Time)
    return Time.at(value).utc if value.is_a?(Integer) || value.is_a?(Float)
    if Date._parse(value.to_s)[:zone]&.match?(/[+-]\d{2}:?[6-9]\d\z/)
      raise(ArgumentError, 'offset minutes must be between 00 and 59')
    end
    Time.parse(value.to_s).tap do
      date = value.to_s.match(/\A\s*(\d{4})-(\d{2})-(\d{2})/)
      next if date.nil? || Date.valid_date?(*date.captures.map { |i| Integer(i, 10) }, Date::GREGORIAN)
      raise(ArgumentError, 'there is no such date')
    end
  rescue ArgumentError, RangeError => e
    raise(RuntimeError, "Cannot parse '#{value}' as Time in (to_time ...): #{e.message}")
  end
end
