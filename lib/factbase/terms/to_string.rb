# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
# Represents a string conversion term 'to_string'.
# This class is used to evaluate a term and return its string representation.
class Factbase::ToString < Factbase::TermBase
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
  # @return [String, nil] The same value as string, or NIL if the operand is absent
  def evaluate(fact, maps, fb)
    assert_args(1)
    vv = _values(0, fact, maps, fb)
    return if vv.nil? || vv.empty? || vv[0].nil?
    vv[0].is_a?(String) ? vv[0].dup : vv[0].to_s
  end
end
