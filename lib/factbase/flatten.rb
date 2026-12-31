# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'time'
require_relative '../factbase'

# Make maps suitable for printing.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Flatten
  # Render UTC with at least nine decimal places. A repeating fraction
  # has no exact ISO 8601 representation, so keep nanoseconds for it.
  # @param [Time] time The timestamp to print
  # @return [String] The ISO 8601 value
  def self.timestamp(time)
    divisor = time.subsec.denominator
    digits = 0
    while divisor > 1
      factor = divisor.gcd(10)
      return time.getutc.iso8601(9) if factor == 1
      divisor /= factor
      digits += 1
    end
    time.getutc.iso8601([digits, 9].max)
  end

  # Constructor.
  def initialize(maps, sorter = '_id')
    @maps = maps
    @sorter = sorter.is_a?(Symbol) ? sorter.to_s : sorter
  end

  # Improve the maps.
  # @return [Array<HashMap>] The hashmaps, but improved
  def it
    @maps
      .sort_by.with_index { |m, i| [Array(m[@sorter]).map { |v| Factbase::Flatten.key(v) }, i] }
      .map { |m| m.sort.to_h }
      .map! { |m| m.transform_values { |v| v.size == 1 ? v[0] : v } }
  end

  # The sorting key of one value: the name of its kind, then the value
  # itself for the kinds that compare, and its text for the rest. Values
  # of different kinds never meet in a comparison this way, which is what
  # made the plain value raise (#618), while numbers stay in their own
  # order instead of the order of their digits (#695).
  # @param [Object] value The value of the sorter property
  # @return [Array] The key to sort by
  def self.key(value)
    case value
    when Numeric
      [0, value, '']
    when Time
      [1, Rational(value), '']
    else
      [2, 0, value.to_s]
    end
  end
end
