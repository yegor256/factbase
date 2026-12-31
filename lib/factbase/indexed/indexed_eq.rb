# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'indexed_positions'

# Indexed term 'eq' that uses the hash-based inverted index for fast equality lookups.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::IndexedEq
  include Factbase::IndexedPositions

  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, _fb, params)
    first_operand = @term.operands[0]
    second_operand = @term.operands[1]
    return unless first_operand.is_a?(Symbol) && _scalar?(second_operand)
    first_operand = first_operand.to_s
    key = [maps.object_id, first_operand, :eq_positions]
    rows = maps.to_a
    buckets =
      positions(key, rows) do |map, index, position|
        seen = Set.new
        map[first_operand]&.each do |value|
          item = normalize(value)
          next unless seen.add?(item)
          index[item] ||= []
          index[item] << position
        end
      end
    keys = _resolve(second_operand, params)
    return unless keys.all? { |v| Factbase::TermBase::TYPES.include?(v.class) }
    matches = keys.flat_map { |k| buckets[normalize(k)] || [] }
    if keys.size > 1
      matches.uniq!
      matches.sort!
    end
    matches.map! { |position| rows[position] }
    maps.respond_to?(:repack) ? maps.repack(matches) : matches
  end

  private

  # Can the index resolve this operand on its own?
  #
  # A Symbol is a query parameter only when it starts with a dollar sign.
  # Without one it names another property, which the index has no value for,
  # so the full scan has to compare the two properties itself.
  #
  # @param [Object] item The second operand of the term
  # @return [Boolean] TRUE if the index can take it
  def _scalar?(item)
    return item.to_s.start_with?('$') if item.is_a?(Symbol)
    item.is_a?(String) || item.is_a?(Time) || item.is_a?(Integer) || item.is_a?(Float)
  end

  def _resolve(operand, params)
    return [operand] unless operand.is_a?(Symbol)
    v = params[operand.to_s]
    return [] if v.nil?
    v.respond_to?(:each) ? v : [v]
  end

  def normalize(value)
    return Rational(value) if value.is_a?(Integer) || (value.is_a?(Float) && value.finite?)
    value
  end
end
