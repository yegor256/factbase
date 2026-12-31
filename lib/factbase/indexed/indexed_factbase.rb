# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require_relative '../../factbase'
require_relative '../../factbase/syntax'
require_relative '../enumerated'
require_relative 'indexed_fact'
require_relative 'indexed_query'
require_relative 'indexed_term'

# A factbase with an index.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::IndexedFactbase
  PLAIN_EXPORT = [Marshal::MAJOR_VERSION, Marshal::MINOR_VERSION, '['.ord].pack('CCC').freeze
  private_constant :PLAIN_EXPORT

  decoor(:origin)
  include Factbase::Enumerated

  SCOPES = ObjectSpace::WeakMap.new
  private_constant :SCOPES

  # Constructor.
  # @param [Factbase] origin Original factbase to decorate
  # @param [Hash] idx Index to use
  # @param [Set] fresh The set of IDs of newly inserted facts
  def initialize(origin, idx = {}, fresh = Set.new)
    raise(ArgumentError, 'Wrong type of original') unless origin.respond_to?(:query)
    @origin = origin
    raise(ArgumentError, 'Wrong type of index') unless idx.is_a?(Hash)
    @idx = idx
    @fresh = fresh
    @scopes = SCOPES[idx] ||= ObjectSpace::WeakMap.new
    @evaluating = ObjectSpace::WeakMap.new
    @origin.observer.watch(@idx) if @origin.is_a?(Factbase)
  end

  # Insert a new fact and return it.
  # @return [Factbase::Fact] The fact just inserted
  def insert
    f = Factbase::IndexedFact.new(@origin.insert, @idx, @fresh)
    @fresh.add(f.object_id)
    f
  end

  # Convert a query to a term.
  # @param [String] query The query to convert
  # @return [Factbase::Term] The term
  def to_term(query)
    t = @origin.to_term(query)
    t.redress!(Factbase::IndexedTerm, idx: @idx)
    t
  end

  # Create a query capable of iterating.
  # @param [String] term The term to use
  # @param [Array<Hash>] maps Possible maps to use
  def query(term, maps = nil)
    term = to_term(term) if term.is_a?(String)
    active = @evaluating[Fiber.current]
    if maps.is_a?(Array) && !(active.respond_to?(:covers?) && active.covers?(maps))
      scope = @scopes[maps] ||= Factbase::IndexedQuery::Scope.new(maps, @idx)
    end
    Factbase::IndexedQuery.new(@origin.query(term, maps), @idx, self, @fresh, scope)
  end

  # A term can run a nested query on the collection already checked by its caller.
  def nest(query)
    previous = @evaluating[Fiber.current]
    @evaluating[Fiber.current] = query
    yield
  ensure
    @evaluating[Fiber.current] = previous
  end

  # Run an ACID transaction.
  # @return [Factbase::Churn] How many facts have been changed (zero if rolled back)
  def txn
    inner_idx = Linked.new(@idx)
    result =
      @origin.txn do |fbt|
        yield(Factbase::IndexedFactbase.new(fbt, inner_idx, @fresh))
      end
    @idx.clear if result.deleted.positive? || result.added.positive?
    @fresh.clear
    result
  end

  # An index of a transaction, which clears the outer index too, so that
  # a fact inserted in the transaction and written to after the commit
  # does not leave the outer index stale.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Linked < Hash
    def initialize(outer)
      super()
      @outer = outer
    end

    def clear
      @outer.clear
      super
    end
  end

  # Export it into a chain of bytes, including both data and index.
  #
  # Here is how you can export it to a file, for example:
  #
  #  fb = Factbase::IndexedFactbase.new(Factbase.new)
  #  fb.insert.foo = 42
  #  File.binwrite("foo.fb", fb.export)
  #
  # The data is binary, it's not a text!
  #
  # @return [String] Binary string containing serialized data and index
  def export
    Marshal.dump({ maps: @origin.export, idx: @idx })
  end

  # Import from a chain of bytes, including both data and index.
  #
  # Here is how you can read it from a file, for example:
  #
  #  fb = Factbase::IndexedFactbase.new(Factbase.new)
  #  fb.import(File.binread("foo.fb"))
  #
  # The facts that existed in the factbase before importing will remain there.
  # The facts from the incoming byte stream will be added to them.
  # If the byte stream doesn't contain an index (for backward compatibility),
  # the index will be empty and will be built on first use.
  #
  # @param [String] bytes Binary string to import
  def import(bytes)
    raise(StandardError, 'The input is nil, cannot load a factbase') if bytes.nil?
    raise(StandardError, 'Empty input, cannot load a factbase') if bytes.empty?
    envelope = Marshal.load(bytes) unless bytes.start_with?(PLAIN_EXPORT)
    if envelope.is_a?(Hash) && envelope.key?(:maps)
      @origin.import(envelope[:maps])
      @idx.merge!(envelope[:idx]) if envelope[:idx].is_a?(Hash)
    else
      @origin.import(bytes)
      @idx.clear
    end
    @fresh.clear
  end

  # Size, the total number of facts in the factbase.
  # @return [Integer] How many facts are in there
  def size
    @origin.size
  end
end
