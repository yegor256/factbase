# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# Indexed term 'lt'.
class Factbase::IndexedLt
  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, _fb, params)
    op1, op2 = @term.operands
    return unless op1.is_a?(Symbol) && _scalar?(op2)
    prop = op1.to_s
    target = op2.is_a?(Symbol) ? bounded(params[op2.to_s]) : op2
    return maps || [] if target.nil?
    target = _floored(target)
    return unless sortable?(maps, prop)
    key = [maps.object_id, prop, :facts]
    @idx[key] ||= { facts: [], count: 0 }
    entry = @idx[key]
    _feed(maps.to_a, entry, prop)
    matched = _search(entry, target)
    maps.respond_to?(:repack) ? maps.repack(matched) : matched
  end

  private

  # The form a value is compared in.
  #
  # +Factbase::Compare+ floors a Time to whole seconds on both sides before it
  # compares, so the index has to do the same, or it decides an order the term
  # itself would not decide and drops a fact the term would have kept.
  #
  # @param [Object] value The value, as the fact holds it
  # @return [Object] The value to compare with
  def _floored(value)
    value.is_a?(Time) ? value.floor : value
  end

  # Picks the value of a parameter that decides the comparison.
  #
  # A fact matches when any of its values passes the comparison with any value
  # of the parameter, hence only the largest value of the parameter matters.
  # When the values can't be compared with each other, there is no bound and
  # all facts are left for the evaluation.
  #
  # @param [Array<Object>] values The values of the parameter, if any
  # @return [Object, nil] The value to compare with
  def bounded(values)
    return if values.is_a?(Array) && values.any? { |v| v.is_a?(Symbol) || !_scalar?(v) }
    values&.max
  rescue ArgumentError
    nil
  end

  def _scalar?(item)
    return item.to_s.start_with?('$') if item.is_a?(Symbol)
    item.is_a?(String) || item.is_a?(Time) || item.is_a?(Integer) || item.is_a?(Float)
  end

  def _feed(facts, entry, prop)
    if entry[:count] > facts.size
      entry[:facts] = []
      entry[:count] = 0
    end
    return unless entry[:count] < facts.size
    facts[entry[:count]..].each_with_index do |fact, i|
      fact[prop]&.each do |v|
        entry[:facts] << [_floored(v), fact, entry[:count] + i]
      end
    end
    entry[:facts].sort_by! { |pair| pair[0] }
    entry[:count] = facts.size
  end

  def sortable?(maps, prop)
    maps.to_a.flat_map { |fact| fact[prop] || [] }.sort!
    true
  rescue ArgumentError
    false
  end

  def _search(entry, target)
    idx = entry[:facts].bsearch_index { |pair| pair[0] >= target }
    res = idx.nil? ? entry[:facts] : entry[:facts][0...idx]
    facts = res.sort_by { |pair| pair[2] }.map { |pair| pair[1] }
    facts.uniq!(&:object_id)
    facts
  end
end
