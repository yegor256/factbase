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
    remember(@seen, vv.map { |values| values.to_set { |value| _key(value) } }, 0)
  end

  private

  # Prefixes with the same suffix share a subtree. When the product visits
  # several such prefixes, update that subtree once and share its result.
  def remember(node, axes, level)
    keys = axes.fetch(level)
    return leaves(node, keys) if level == axes.size - 1
    replacements = {}.compare_by_identity
    keys.reduce(false) do |fresh, key|
      child = node[key]
      if replacements.key?(child)
        node[key] = replacements.fetch(child).freeze
        fresh
      else
        branch = writable(child)
        changed = remember(branch, axes, level + 1)
        node[key] = replacements[child] = changed ? branch : child
        changed || fresh
      end
    end
  end

  # Keep uniquely owned nodes mutable for scalar insertions. Copying a
  # shared node introduces another reference to each of its existing children.
  def writable(child)
    return {} unless child
    return child unless child.frozen?
    child.each_value(&:freeze)
    child.dup
  end

  def leaves(node, keys)
    keys.reduce(false) do |fresh, key|
      next fresh if node.key?(key)
      node[key] = true
    end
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
