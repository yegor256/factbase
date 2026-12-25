# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'others'
require_relative '../factbase'
require_relative 'enumerated'

# A decorator of a Factbase, that checks invariants on every set.
#
# For example, you can use this decorator if you want to make sure that
# no property +b+ is set to a +String+ value:
#
#  fb = Factbase::Inv.new(Factbase.new) do |p, v|
#    raise "b cannot be a string" if p == 'b' && v.is_a?(String)
#  end
#
# The first block argument is the property name (a +String+), the second
# is the value being assigned.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Inv
  decoor(:fb)
  include Factbase::Enumerated

  def initialize(fb, &block)
    raise(ArgumentError, 'The "fb" is nil') if fb.nil?
    @fb = fb
    @block = block
  end

  def insert
    Fact.new(@fb.insert, @block, @record)
  end

  def query(query, maps = nil)
    Query.new(@fb.query(query, maps), @block, self, @record)
  end

  def import(bytes)
    probe = Factbase.new
    probe.import(bytes)
    probe.query('(always)').each do |f|
      f.all_properties.each do |p|
        f[p].each { |v| @block.call(p, v) }
      end
    end
    @fb.import(bytes)
  end

  def txn
    @fb.txn do |fbt|
      tx = Transaction.new(fbt, &@block)
      catch(:commit) { yield(tx) }
      tx.validate
    ensure
      tx&.finish
    end
  end

  # Maps yielded by each allow edits without going through a setter.
  # Check new values still present when the transaction is about to commit.
  class Transaction < Factbase::Inv
    def initialize(fb, &)
      super
      @observed = {}.compare_by_identity
      @checked = {}.compare_by_identity
      @record = method(:record)
    end

    def each
      return to_enum(__method__) unless block_given?
      @fb.each do |map|
        source = map._source
        @observed[source] ||= [map, map.to_h, @checked.fetch(source, []).size]
        yield(map)
      end
    end

    def finish
      @observed.clear
      @checked.clear
    end

    # The first write can replace all backing maps with copies.
    def validate
      return if @observed.empty?
      before = {}.compare_by_identity
      @observed.each_value { |map, original, offset| before[map._source] ||= [original, offset] }
      @fb.each do |map|
        source = map._source
        next unless before.key?(source)
        original, offset = before[source]
        @checked.fetch(source, []).drop(offset).each { |key, value| (original[key] ||= []) << value }
        source.each do |key, values|
          next if values.eql?(original[key])
          seen = original.fetch(key, []).tally
          Array(values).each do |value|
            @block.call(key, value) unless seen.fetch(value, 0).positive?
            seen[value] -= 1 if seen.key?(value)
          end
        end
      end
    end

    private

    def record(fact, name, value)
      (@checked[fact._source] ||= []) << [name, value.dup] unless @observed.empty?
    end
  end

  # Fact decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  #
  class Fact
    def initialize(fact, block, record = nil)
      @record = record
      @fact = fact
      @block = block
    end

    def to_s
      @fact.to_s
    end

    def all_properties
      @fact.all_properties
    end

    # Original map behind the decorated fact.
    def _source
      @fact._source
    end

    others do |*args|
      k = args[0].to_s
      writing = k.end_with?('=')
      @block.call(k[0..-2], args[1]) if writing
      @fact.method_missing(*args).tap do
        @record&.call(@fact, k[0..-2], args[1]) if writing
      end
    end
  end

  # Query decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  #
  class Query
    include Enumerable
    decoor(:query)

    def initialize(query, block, fb, record = nil)
      @record = record
      @query = query
      @block = block
      @fb = fb
    end

    def to_s
      @query.to_s
    end

    def each(fb = @fb, params = {})
      return to_enum(__method__, fb, params) unless block_given?
      @query.each(fb, params) do |f|
        yield(Fact.new(f, @block, @record))
      end
    end

    def one(fb = @fb, params = {})
      @query.one(fb, params)
    end

    def delete!(fb = @fb)
      @query.delete!(fb)
    end
  end
end
