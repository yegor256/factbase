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
    term = to_term(term) if term.is_a?(String)
    Factbase::CachedQuery.new(
      @origin.query(term, maps), @cache, self, cacheable: maps.nil? && !term.abstract? && builtin?(term)
    )
  end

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

  def builtin?(term)
    return true unless term.is_a?(Factbase::Term)
    return false unless term.op == :at || Factbase::Term::TERMS.key?(term.op)
    term.operands.all? { |operand| builtin?(operand) }
  end
end
