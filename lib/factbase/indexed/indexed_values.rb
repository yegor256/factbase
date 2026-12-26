# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# Read an index column from maps with either individual values or lists.
module Factbase::IndexedValues
  private

  def column(value)
    return [] if value.nil?
    value.is_a?(Array) ? value : [value]
  end
end
