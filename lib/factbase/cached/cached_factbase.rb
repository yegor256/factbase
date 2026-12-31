# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require_relative '../../factbase'
require_relative '../../factbase/syntax'
require_relative '../enumerated'
require_relative 'cached_fact'
require_relative 'cached_query'
require_relative 'cached_term'

# A factbase with a cache.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::CachedFactbase
  decoor(:origin)
  include Factbase::Enumerated

  # Constructor.
  # @param [Factbase] origin Original factbase to decorate
  # @param [Hash] cache Cache to use
  def initialize(origin, cache = {})
    raise(ArgumentError, 'Wrong type of original') unless origin.respond_to?(:query)
    @origin = origin
    raise(ArgumentError, 'Wrong type of cache') unless cache.is_a?(Hash)
    @cache = cache
  end

  # Insert a new fact and return it.
  # @return [Factbase::Fact] The fact just inserted
  def insert
    @cache[:__dirty__] = true
    Factbase::CachedFact.new(@origin.insert, @cache, fresh: true)
  end

  # Import facts from a binary buffer.
  # @param [String] data The data to import
  def import(data)
    @cache.clear
    @origin.import(data)
  end

  # Convert a query to a term.
  # @param [String] query The query to convert
  # @return [Factbase::Term] The term
  def to_term(query)
    t = @origin.to_term(query)
    t.redress!(Factbase::CachedTerm, cache: @cache) if builtin?(t)
    t
  end

  # Create a query capable of iterating.
  # @param [String] term The term to use
  # @param [Array<Hash>] maps Possible maps to use
  def query(term, maps = nil)
    if maps
      return Factbase::CachedQuery.new(@origin.query(uncached(term), maps), @cache, self, cacheable: false)
    end
    term = to_term(term) if term.is_a?(String)
    Factbase::CachedQuery.new(@origin.query(term, maps), @cache, self, cacheable: maps.nil? && cacheable?(term))
  end

  # A caller can edit a supplied subset without writing to the factbase.
  # Leave the original compiled term available for full queries.
  def uncached(term)
    return term unless term.is_a?(Factbase::CachedTerm)
    Factbase::Term.new(term.op, term.operands.map { |op| uncached(op) })
  end
  private :uncached

  # Run an ACID transaction.
  #
  # The cache is dropped only when the transaction changed something, or
  # when it failed, since then it is not known what it changed.
  #
  # @return [Factbase::Churn] How many facts have been changed (zero if rolled back)
  def txn
    churn = nil
    churn =
      @origin.txn do |fbt|
        yield(Factbase::CachedFactbase.new(fbt, {}))
      end
  ensure
    @cache.clear if churn.nil? || !churn.zero?
  end

  private

  # Check whether a term can be cached.
  # @param [Factbase::Term] term The term to inspect
  # @return [Boolean] TRUE if cacheable
  def cacheable?(term)
    !term.abstract? && !traced?(term) && builtin?(term)
  end

  # Check whether the term or any of its sub-terms is traced.
  # @param [Object] term The term or operand to inspect
  # @return [Boolean] TRUE if traced
  def traced?(term)
    return false unless term.is_a?(Factbase::Term)
    return true if term.op == :traced
    term.operands.any? { |operand| traced?(operand) }
  end

  def builtin?(term)
    return true unless term.is_a?(Factbase::Term)
    return false unless term.op == :at || Factbase::Term::TERMS.key?(term.op)
    term.operands.all? { |operand| builtin?(operand) }
  end
end
