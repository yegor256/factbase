# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'indexed_values'

# The value-ordered entries shared by the four indexed range operators.
module Factbase::RangeIndex
  include Factbase::IndexedValues

  private

  def entry(maps, prop)
    entry = @idx[[maps.object_id, prop, :facts]] ||= { facts: [], count: 0 }
    size = maps.size
    entry.replace(facts: [], count: 0) if size < entry[:count]
    if size > entry[:count]
      if entry[:facts]
        added = []
        maps.to_a[entry[:count]..].each_with_index do |fact, i|
          column(fact[prop]).each { |value| added << [_floored(value), fact, entry[:count] + i] }
        end
        entry[:facts] = merge(entry[:facts], added)
      end
      entry[:count] = size
    end
    entry if entry[:facts]
  end

  def merge(before, added)
    return before if added.empty?
    added.sort_by!(&:first)
    return added if before.empty?
    boundary = before.last.first <=> added.first.first
    return if boundary.nil?
    return before.concat(added) if boundary <= 0
    ordered = []
    left = 0
    right = 0
    while left < before.size && right < added.size
      cmp = before[left].first <=> added[right].first
      return if cmp.nil?
      if cmp <= 0
        ordered << before[left]
        left += 1
      else
        ordered << added[right]
        right += 1
      end
    end
    ordered.concat(before[left..]).concat(added[right..])
  rescue ArgumentError
    nil
  end
end
