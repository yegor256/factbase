# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# The 'empty' term checks for emptiness in the results of a query evaluation.
class Factbase::Empty < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = :empty
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Boolean] The result of the emptiness check
  def evaluate(fact, maps, fb)
    assert_args(1)
    the_fact(fact)
    fb.query(predicate(@operands[0]), maps).each(fb, fact) do # rubocop:disable Lint/UnreachableLoop
      return false
    end
    true
  end
end
