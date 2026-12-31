# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'indexed_values'

# Indexed term 'and'.
class Factbase::IndexedAnd
  include Factbase::IndexedValues

  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, fb, params)
    return if @idx.nil?
    key = [maps.object_id, @term.operands.first, @term.op]
    r = nil
    if @term.operands.all? { |o| o.op == :eq } && @term.operands.size > 1 \
      && @term.operands.all? { |o| o.operands.first.is_a?(Symbol) && _scalar?(o.operands[1]) }
      props = @term.operands.map { |o| o.operands.first }.sort!
      key = [maps.object_id, props, :multi_and_eq]
      entry = @idx[key]
      maps_array = maps.to_a
      if entry.nil? || entry[:indexed_count] > maps_array.size
        entry = { index: {}, indexed_count: 0, pos: {}.compare_by_identity }
        @idx[key] = entry
      end
      if entry[:indexed_count] < maps_array.size
        maps_array[entry[:indexed_count]..].each_with_index do |m, i|
          entry[:pos][m] = entry[:indexed_count] + i
          _all_tuples(m, props).each do |t|
            key = t.map { |value| normalize(value) }
            entry[:index][key] ||= []
            entry[:index][key] << m
          end
        end
        entry[:indexed_count] = maps_array.size
      end
      groups =
        @term.operands.sort_by { |o| o.operands.first }.map do |o|
          if o.operands[1].is_a?(Symbol)
            params[o.operands[1].to_s] || []
          else
            [o.operands[1]]
          end
        end
      return unless groups.all? { |keys| keys.all? { |v| Factbase::TermBase::TYPES.include?(v.class) } }
      tuples = Enumerator.product(*groups)
      j =
        tuples.flat_map do |t|
          entry[:index][t.map { |value| normalize(value) }] || []
        end
      j.uniq!(&:object_id)
      j.sort_by! { |m| entry[:pos][m] }
      r = maps.respond_to?(:repack) ? maps.repack(j) : j
    else
      fail = false
      copying = %i[head sorted inverted]
      @term.operands.each do |o|
        next if copying.include?(o.op)
        n = o.predict(maps, fb, params)
        if n.nil?
          fail = true
          break
        end
        if r.nil?
          r = n
        elsif n.size < r.size * 8
          small, large = n.size < r.size ? [n.to_a, r.to_a] : [r.to_a, n.to_a]
          ids = Set.new(small.map(&:object_id))
          r = large.select { |f| ids.include?(f.object_id) }
          r = maps.repack(r) if maps.respond_to?(:repack)
        end
        break if r.size < maps.size / 32
        break if r.size < 128
      end
      return if fail
    end
    r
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

  def _all_tuples(fact, props)
    values = props.map { |p| column(fact[p.to_s]) }
    return [] if values.any?(&:empty?)
    values[0].product(*values[1..])
  end

  def normalize(value)
    return Rational(value) if value.is_a?(Integer) || (value.is_a?(Float) && value.finite?)
    value
  end
end
