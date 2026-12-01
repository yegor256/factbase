# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../factbase'
require_relative 'sort_key'

# Make maps suitable for printing.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Flatten
  include Factbase::SortKey

  # Constructor.
  def initialize(maps, sorter = '_id')
    @maps = maps
    @sorter = sorter
  end

  # Improve the maps.
  # @return [Array<HashMap>] The hashmaps, but improved
  def it
    @maps
      .sort_by.with_index { |m, i| [Array(m[@sorter]).map { |v| sort_key(v) }, i] }
      .map { |m| m.sort.to_h }
      .map! { |m| m.transform_values { |v| v.size == 1 ? v[0] : v } }
  end
end
