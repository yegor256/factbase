# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
# Represents a float conversion term 'to_float'.
# This class is used to evaluate a term and return its float representation.
class Factbase::ToFloat < Factbase::TermBase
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
  # @return [Float, nil] Float representation of the value, or NIL if the operand is absent
  def evaluate(fact, maps, fb)
    assert_args(1)
    vv = _values(0, fact, maps, fb)
    return if vv.nil? || vv.empty? || vv[0].nil?
    value = decoded(vv[0])
    result = to_float(value)
    if result.zero? && value.is_a?(String) && value.match?(/\A\s*[+-]?[0.]*[1-9]/)
      raise(RuntimeError, "Cannot convert '#{value}' to Float in (to_float ...): number is out of range")
    end
    result
  end

  private

  def to_float(value)
    return Float(value) if value.is_a?(Time)
    raise(ArgumentError, 'underscores are not allowed') if value.to_s.include?('_')
    Float(value.to_s)
  rescue ArgumentError, TypeError => e
    raise(RuntimeError, "Cannot convert '#{value}' to Float in (to_float ...): #{e.message}")
  end
end
