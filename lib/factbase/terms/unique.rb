# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'
# The Factbase::Unique class provides functionality for evaluating the uniqueness
# of terms based on provided operands and facts.
class Factbase::Unique < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @seen = {}
  end

  # Forget the tuples seen while earlier facts were evaluated.
  # @return [Hash] The prefixes left, none of them
  def forget
    @seen.clear
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Boolean] True if the value is unique, false otherwise
  def evaluate(fact, maps, fb)
    raise(ArgumentError, "Too few operands for 'unique' (at least 1 expected)") if @operands.empty?
    vv = (0..(@operands.size - 1)).map { |i| _values(i, fact, maps, fb) }
    return false if vv.any?(nil)
    return false if vv.any?(&:empty?)
    updates = additions(@seen, vv.map { |values| values.map { |value| _key(value) } }, 0)
    @seen.merge!(updates)
    !updates.empty?
  end

  private

  # Return only the branches this product extends. Prefixes with the same
  # suffix share a subtree; compute its replacement once and leave it intact
  # for prefixes that are outside the current product.
  def additions(node, axes, level)
    changes = {}
    replacements = {}.compare_by_identity
    axes.fetch(level).each do |value|
      child = node[value]
      if level == axes.size - 1
        changes[value] = true unless child
      else
        replacement =
          replacements.fetch(child) do
            branch = child || {}
            extra = additions(branch, axes, level + 1)
            replacements[child] = extra.empty? ? child : branch.merge(extra)
          end
        changes[value] = replacement unless replacement.equal?(child)
      end
    end
    changes
  end

  # The form a value is remembered in.
  #
  # A Set tells its members apart with +eql?+, which says that 1 and 1.0 are
  # two values, while +eq+ compares with +==+, which says they are one. A
  # number is therefore remembered as an exact rational, so that both of them
  # count as the value already seen.
  #
  # @param [Object] value The value, as the fact holds it
  # @return [Object] The form to remember it in
  def _key(value)
    return value unless value.is_a?(Integer) || value.is_a?(Float)
    return value if value.is_a?(Float) && !value.finite?
    Rational(value)
  end
end
