# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
require_relative 'boolean'
require_relative 'simplified'
# The 'and' term that represents a logical AND operation between multiple operands.
class Factbase::And < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = :and
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @yield [Object] The first operand that failed, if any
  # @return [Boolean] True if all operands evaluate to true, false otherwise
  def evaluate(fact, maps, fb)
    (0..(@operands.size - 1)).each do |i|
      next if Factbase::Boolean.new(_values(i, fact, maps, fb), @operands[i]).bool?
      yield(@operands[i]) if block_given?
      return false
    end
    true
  end

  def simplify
    Factbase::Term.new(@op, Factbase::Simplified.new(@operands).unique)
  end
end
