# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# Positions can only be reused while the indexed prefix has the same rows in the same order.
module Factbase::IndexedPositions
  private

  def positions(key, rows)
    entry = @idx.fetch(key, nil)
    prefix = entry&.fetch(:prefix, nil)
    if prefix.nil? || prefix.size > rows.size || prefix.each_index.any? { |i| !prefix[i].equal?(rows[i]) }
      prefix = []
      entry = { prefix: prefix, buckets: {} }
      @idx[key] = entry
    end
    if prefix.size < rows.size
      (prefix.size...rows.size).each { |i| yield(rows[i], entry[:buckets], i) }
      entry[:prefix] = rows.dup
    end
    entry[:buckets]
  end
end
