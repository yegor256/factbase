# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'others'
require_relative '../factbase'
require_relative 'accum'
require_relative 'enumerated'
require_relative 'fact'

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
    Fact.new(@fb.insert, @block)
  end

  def query(query, maps = nil)
    Query.new(@fb.query(query, maps), @block, self)
  end

  def import(bytes)
    probe = Factbase.new
    probe.import(bytes)
    probe.each do |map|
      map.each do |property, values|
        unless property.is_a?(String) && values.is_a?(Array) && !values.empty?
          values = Factbase::Accum.new(Factbase::Fact.new(map), {}, true)[property]
        end
        values.each { |value| @block.call(property, value) }
      end
    end
    @fb.import(bytes)
  end

  def txn
    @fb.txn do |fbt|
      yield(Factbase::Inv.new(fbt, &@block))
    end
  end

  # Fact decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  #
  class Fact
    def initialize(fact, block)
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
      @block.call(k[0..-2], args[1]) if k.end_with?('=')
      @fact.method_missing(*args)
    end
  end

  # Query decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  #
  class Query
    include Enumerable
    decoor(:query)

    def initialize(query, block, fb)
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
        yield(Fact.new(f, @block))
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
