# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# This class represents a specialized 'sum' term.
# This term calculates the sum of values for a specified key.
class Factbase::Sum < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = :sum
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] _fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] _fb Factbase to use for sub-queries
  # @return [Integer, Float] The sum of values for the specified key across all maps,
  #   a Float if any of the values is a Float
  def evaluate(_fact, maps, _fb)
    assert_args(1)
    k = @operands[0]
    raise(ArgumentError, "A symbol is expected, but '#{k}' provided") unless k.is_a?(Symbol)
    Enumerator.new do |values|
      maps.each do |m|
        vv = m[k.to_s]
        next if vv.nil?
        vv = [vv] unless vv.respond_to?(:to_a)
        vv.each do |v|
          unless v.is_a?(Integer) || v.is_a?(Float)
            raise(ArgumentError, "The value '#{v}' of the '#{k}' property is not a number, can't sum it up")
          end
          values << v
        end
      end
    end.sum
  end
end
