# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
# Represents an integer conversion term 'to_integer'.
# This class is used to evaluate a term and return its integer representation.
class Factbase::ToInteger < Factbase::TermBase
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
  # @return [Integer, nil] Integer representation of the value, or NIL if the operand is absent
  def evaluate(fact, maps, fb)
    assert_args(1)
    vv = _values(0, fact, maps, fb)
    return if vv.nil? || vv.empty? || vv[0].nil?
    to_integer(decoded(vv[0]))
  end

  private

  def to_integer(value)
    return 1 if value == true
    return 0 if value == false
    if value.is_a?(String)
      raise(ArgumentError, 'underscores are not allowed') if value.include?('_')
      return Integer(value, 10)
    end
    Integer(value)
  rescue ArgumentError, TypeError, FloatDomainError => e
    raise(RuntimeError, "Cannot convert '#{value}' to Integer in (to_integer ...): #{e.message}")
  end
end
