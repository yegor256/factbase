# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# A class representing a traced term in the factbase.
# This class is responsible for evaluating a term and printing
# its evaluation result for tracing purposes.
class Factbase::Traced < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = 'traced'
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Object] Return value of the traced term
  def evaluate(fact, maps, fb)
    assert_args(1)
    t = @operands[0]
    raise(ArgumentError, "A term is expected, but '#{t}' provided") unless t.is_a?(Factbase::Term) || t.is_a?(Factbase::TermBase)
    r = t.evaluate(fact, maps, fb)
    text = r.to_s
    text = text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless text.encoding.ascii_compatible?
    puts("#{self} -> #{text}") # rubocop:disable Lint/Debugger
    r
  end
end
