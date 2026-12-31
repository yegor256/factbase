# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'indexed_fact'

# Query with an index, a decorator of another query.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::IndexedQuery
  include Enumerable

  # Constructor.
  # @param [Factbase::Query] origin Original query
  # @param [Hash] idx The index
  # @param [Factbase] fb The factbase
  # @param [Set] fresh The set of IDs of newly inserted facts
  # @param [Scope, nil] scope Guard for an explicit mutable array of maps
  def initialize(origin, idx, fb, fresh, scope = nil)
    @origin = origin
    @idx = idx
    @fb = fb
    @fresh = fresh
    @scope = scope
  end

  # Print it as a string.
  # @return [String] The query as a string
  def to_s
    @origin.to_s
  end

  # Iterate facts one by one.
  # @param [Factbase] fb The factbase
  # @param [Hash] params Optional params accessible in the query via the "$" symbol
  # @yield [Fact] Facts one-by-one
  # @return [Integer] Total number of facts yielded
  # @todo #1017:60min Yield the facts one by one, the way the plain query does.
  #  The facts are collected before any of them is yielded, so a caller that
  #  breaks out of the loop still pays for every remaining fact, and a term
  #  that raises on a later fact raises even though the caller never asked to
  #  see it. Streaming here breaks test_materializes_before_iterating, which
  #  relies on the snapshot to keep a nested sub-query stable while the block
  #  inserts facts, so a way to keep that guarantee without collecting first
  #  has to be found before this can change.
  def each(fb = @fb, params = {})
    return to_enum(__method__, fb, params) unless block_given?
    @scope&.refresh
    n = 0
    found =
      begin
        nesting { @origin.each(fb, params).to_a }
      ensure
        @fresh.clear
      end
    found.each do |f|
      yield(Factbase::IndexedFact.new(f, @idx, @fresh))
      n += 1
    end
    n
  end

  # Read a single value.
  # @param [Factbase] fb The factbase
  # @param [Hash] params Optional params accessible in the query via the "$" symbol
  # @return [String|Integer|Float|Time|Array|NilClass] The value evaluated
  def one(fb = @fb, params = {})
    @scope&.refresh
    nesting { @origin.one(fb, params) }.tap { @fresh.clear }
  end

  # Delete all facts that match the query.
  #
  # When one or more facts are deleted, the index is cleared so that
  # stale references are not retained. When the query matches no facts
  # and the deleted count is zero, the existing index is preserved.
  #
  # @param [Factbase] fb The factbase
  # @return [Integer] Total number of facts deleted
  def delete!(fb = @fb, **)
    cleared = false
    @scope&.refresh
    nesting { @origin.delete!(fb, **) }.tap do |count|
      @idx.clear if count.positive?
      cleared = true
    end
  ensure
    @idx.clear unless cleared
    @fresh.clear
  end

  # Detect replacement and reordering in caller-owned arrays of maps.
  class Scope
    def initialize(maps, idx)
      @maps = maps
      @idx = idx
      @before = nil
    end

    def refresh
      if current?
        @before.concat(@maps.drop(@before.size)) if @before.size < @maps.size
      else
        @idx.delete_if { |key, _| key.is_a?(Array) && key.first == @maps.object_id }
        @before = @maps.dup
      end
    end

    private

    def current?
      @before && @before.size <= @maps.size &&
        @before.each_index.all? { |i| @before[i].equal?(@maps[i]) }
    end
  end

  private

  def nesting(&)
    return yield unless @fb.respond_to?(:nest)
    @fb.nest(@origin, &)
  end
end
