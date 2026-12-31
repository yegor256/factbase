# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'others'
require_relative '../factbase'
require_relative 'churn'
require_relative 'lazy_taped_hash'

# A decorator of a Factbase, that counts all operations and then returns
# an instance of Factbase::Churn.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Tallied
  attr_reader :churn

  def initialize(fb, churn = Factbase::Churn.new)
    raise(ArgumentError, 'The "fb" is nil') if fb.nil?
    @fb = fb
    @churn = churn
  end

  decoor(:fb)

  def each
    return to_enum(__method__) unless block_given?
    @fb.each do |map|
      map.record { |journal| Counted.new(journal, @churn) } if map.is_a?(Factbase::LazyTaped::LazyTapedHash)
      yield(map)
    end
  end

  # A map reached through each can record changes without calling a fact setter.
  class Counted
    def initialize(journal, churn)
      @journal = journal
      @churn = churn
    end

    def append(id)
      @journal.append(id)
      @churn.append(0, 0, 1)
    end
  end
  private_constant :Counted

  def insert
    Fact.new(@fb.insert, @churn).tap { @churn.append(1, 0, 0) }
  end

  def query(query, maps = nil)
    Query.new(@fb.query(query, maps), @churn, self)
  end

  def import(bytes)
    probe = Factbase.new
    probe.import(bytes)
    @fb.import(bytes)
    @churn.append(probe.size, 0, 0)
  end

  def txn
    before = @churn.dup
    commit = false
    completed = false
    @fb.txn do |fbt|
      catch(:rollback) do
        thrown = true
        catch(:commit) do
          yield(Factbase::Tallied.new(fbt, @churn))
          thrown = false
        end
        commit = true
        throw(:commit) if thrown
      end
    end.tap { completed = true }
  ensure
    revert(before) unless completed && commit
  end

  # Bring the counter back to where it was, in place, so that the object
  # the caller passed to the constructor sees the rollback too.
  # @param [Factbase::Churn] before The counter as it was before the transaction
  def revert(before)
    @churn.append(before.inserted - @churn.inserted, before.deleted - @churn.deleted, before.added - @churn.added)
  end
  private :revert

  # Fact decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Fact
    def initialize(fact, churn)
      @fact = fact
      @churn = churn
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
      r = @fact.method_missing(*args)
      @churn.append(0, 0, 1) if args[0].to_s.end_with?('=')
      r
    end
  end

  # Query decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Query
    include Enumerable

    def initialize(query, churn, fb)
      @query = query
      @churn = churn
      @fb = fb
    end

    def to_s
      @query.to_s
    end

    def one(fb = @fb, params = {})
      @query.one(fb, params)
    end

    def each(fb = @fb, params = {}, &)
      return to_enum(__method__, fb, params) unless block_given?
      @query.each(fb, params) do |f|
        yield(Fact.new(f, @churn))
      end
    end

    def delete!(fb = @fb)
      c = @query.delete!(fb)
      @churn.append(0, c, 0)
      c
    end
  end
end
