# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'tago'
require_relative '../../factbase'
require_relative '../indexed/indexed_absent'
require_relative '../indexed/indexed_and'
require_relative '../indexed/indexed_eq'
require_relative '../indexed/indexed_exists'
require_relative '../indexed/indexed_gt'
require_relative '../indexed/indexed_gte'
require_relative '../indexed/indexed_lt'
require_relative '../indexed/indexed_lte'
require_relative '../indexed/indexed_not'
require_relative '../indexed/indexed_one'
require_relative '../indexed/indexed_or'
require_relative '../indexed/indexed_unique'

# Term with an index.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
module Factbase::IndexedTerm
  ARITIES = { eq: 2, lt: 2, lte: 2, gt: 2, gte: 2, exists: 1, absent: 1, one: 1, not: 1 }.freeze

  # Reduces the provided list of facts (maps) to a smaller array, if it's possible.
  #
  # NIL must be returned if indexing is prohibited in this case.
  #
  # @param [Array<Hash>] maps Array of facts
  # @param [Factbase] fb Factbase to use for sub-queries
  # @param [Hash] params Key/value params to use
  # @return [Array<Hash>|nil] Returns a new array, or NIL if the original array must be used
  def predict(maps, fb, params)
    if @terms.key?(@op)
      t = @terms[@op]
      return t.predict(maps, fb, params) if t.respond_to?(:predict)
    end
    m = :"#{@op}_predict"
    return __send__(m, maps, fb, params) if respond_to?(m)
    index(maps, fb, params)
  rescue Factbase::Term::Wrapped => e
    raise(e)
  rescue NoMethodError => e
    raise(RuntimeError, "Probably the term '#{@op}' is not defined at #{self}: #{e.message}")
  rescue StandardError => e
    raise(RuntimeError, "#{e.message.inspect} at #{self} at #{e.backtrace[0]}")
  end

  private

  def malformed?(term)
    expected = ARITIES[term.op]
    return true if expected && term.operands.size != expected
    return false unless %i[and or not].include?(term.op)
    term.operands.any? { |child| child.is_a?(Factbase::Term) && malformed?(child) }
  end

  # Asks the index to reduce the maps. An index that cannot compare the
  # values returns NIL, so the term is evaluated on all maps and raises
  # the same error as the plain factbase does.
  def index(maps, fb, params)
    return if malformed?(self)
    return if unsupported?(self, params)
    return if @op == :and && @operands.any? { |o| o.is_a?(Factbase::Term) && unsupported?(o, params) }
    _init_indexes unless @indexes
    @indexes[@op].predict(maps, fb, params) if @indexes.key?(@op)
  rescue ArgumentError
    nil
  end

  # Let ordinary evaluation report invalid values only if it reaches this comparison.
  def unsupported?(term, params)
    return false unless term.op == :eq
    operand = term.operands[1]
    return false unless operand.is_a?(Symbol) && operand.to_s.start_with?('$')
    values = params[operand.to_s]
    values.is_a?(Array) && values.any? { |v| Factbase::TermBase::TYPES.none? { |type| v.is_a?(type) } }
  end

  def _init_indexes
    @indexes = {
      eq: Factbase::IndexedEq.new(self, @idx),
      lt: Factbase::IndexedLt.new(self, @idx),
      lte: Factbase::IndexedLte.new(self, @idx),
      gt: Factbase::IndexedGt.new(self, @idx),
      gte: Factbase::IndexedGte.new(self, @idx),
      one: Factbase::IndexedOne.new(self, @idx),
      exists: Factbase::IndexedExists.new(self, @idx),
      absent: Factbase::IndexedAbsent.new(self, @idx),
      unique: Factbase::IndexedUnique.new(self, @idx),
      and: Factbase::IndexedAnd.new(self, @idx),
      not: Factbase::IndexedNot.new(self, @idx),
      or: Factbase::IndexedOr.new(self, @idx)
    }
  end
end
