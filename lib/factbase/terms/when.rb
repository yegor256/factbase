# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
require_relative 'boolean'
# The 'when' class represents a conditional term in the Factbase.
# It evaluates the operands based on a logical "when" operation.
class Factbase::When < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = :when
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Boolean] True if first operand is false OR both are true
  def evaluate(fact, maps, fb)
    assert_args(2)
    @operands.each do |o|
      next if o.is_a?(Factbase::TermBase) || o.is_a?(Symbol)
      next if o.is_a?(TrueClass) || o.is_a?(FalseClass)
      raise(ArgumentError, "A term is expected, but '#{o}' provided")
    end
    return true unless Factbase::Boolean.new(_values(0, fact, maps, fb), @operands[0]).bool?
    Factbase::Boolean.new(_values(1, fact, maps, fb), @operands[1]).bool?
  end
end
