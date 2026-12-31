# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
# Evaluates whether a value is inverted within a given factbase context.
class Factbase::Inverted < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = 'inverted'
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] _fact The fact
  # @param [Array<Hash>] _maps All maps available
  # @param [Factbase] _fb Factbase to use for sub-queries
  # @return [Boolean] Whether the value is inverted
  def evaluate(_fact, _maps, _fb)
    validate
    true
  end

  def predict(maps, fb, params)
    validate
    _flatten(fb.query(@operands[0], maps).each(fb, params).to_a.reverse)
  end

  private

  def validate
    assert_args(1)
    term = @operands[0]
    raise(ArgumentError, "A term is expected, but '#{term}' provided") unless term.is_a?(Factbase::Term)
  end
end
