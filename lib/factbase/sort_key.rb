# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../factbase'

# Shared ordering for heterogeneous fact properties.
module Factbase::SortKey
  private

  # The sorting key of one value: the name of its kind, then the value
  # itself for the kinds that compare, and its text for the rest. Values
  # of different kinds never meet in a comparison this way, which is what
  # made the plain value raise (#618), while numbers stay in their own
  # order instead of the order of their digits (#695).
  # @param [Object] value The value of the sorter property
  # @return [Array] The key to sort by
  def sort_key(value)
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
