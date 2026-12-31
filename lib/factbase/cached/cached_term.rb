# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# Term with a cache.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
module Factbase::CachedTerm
  # Does it match the fact?
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [bool] TRUE if matches
  def evaluate(fact, maps, fb)
    return super unless static? && !abstract?
    return super if %i[head unique].include?(@op)
    return super if fact.nil?
    key = [maps.object_id, to_s]
    @cache[key] = super unless @cache.key?(key)
    Factbase::CachedTerm.detached(@cache[key])
  end

  # Return an independent result, including the mutable elements in lists.
  # @param [Object] value A cached answer
  # @return [Object] An answer the caller can change
  def self.detached(value)
    return value.map { |item| detached(item) } if value.is_a?(Array)
    value.is_a?(String) || value.is_a?(Time) ? value.dup : value
  end
end
