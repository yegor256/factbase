# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'monitor'
require_relative '../../factbase'
require_relative '../enumerated'

# A synchronous thread-safe factbase.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::SyncFactbase
  decoor(:origin)
  include Factbase::Enumerated

  # Constructor.
  # @param [Factbase] origin Original factbase to decorate
  # @param [Monitor] monitor Monitor to use for synchronization
  def initialize(origin, monitor = Monitor.new)
    raise(ArgumentError, 'The "origin" is nil') if origin.nil?
    @origin = origin
    @monitor = monitor
  end

  # Insert a new fact and return it.
  # @return [Factbase::Fact] The fact just inserted
  def insert
    try_lock do
      @origin.insert
    end
  end

  # Iterate the maps, taken together under the monitor.
  # @yield [Hash] Maps one by one
  # @return [Integer] How many maps there were
  def each(&)
    return to_enum(__method__) unless block_given?
    maps = try_lock { @origin.to_enum(:each).to_a }
    maps.each(&)
    maps.size
  end

  # Size of the factbase.
  # @return [Integer] How many facts there are
  def size
    try_lock { @origin.size }
  end

  # Export it into a chain of bytes.
  # @return [String] Binary string containing serialized data
  def export
    try_lock { @origin.export }
  end

  # Import from a chain of bytes. An array result has its own membership,
  # with the same fact maps as the original result.
  # @param [String] bytes Binary string to import
  def import(bytes)
    try_lock do
      result = @origin.import(bytes)
      result.is_a?(Array) ? result.dup : result
    end
  end

  # Convert a query to a term.
  # @param [String] query The query to convert
  # @return [Factbase::Term] The term
  def to_term(query)
    @origin.to_term(query)
  end

  # Create a query capable of iterating.
  # @param [String] term The query to use for selections
  # @param [Array<Hash>] maps Possible maps to use
  def query(term, maps = nil)
    term = to_term(term) if term.is_a?(String)
    require_relative('sync_query')
    Factbase::SyncQuery.new(@origin.query(term, maps), @monitor, self)
  end

  # Run an ACID transaction.
  # @return [Factbase::Churn] How many facts have been changed (zero if rolled back)
  # @yield [Factbase] Block to execute in transaction
  def txn
    try_lock do
      @origin.txn do |fbt|
        yield(Factbase::SyncFactbase.new(fbt, @monitor))
      end
    end
  end

  private

  def try_lock(&)
    @monitor.synchronize(&)
  end
end
