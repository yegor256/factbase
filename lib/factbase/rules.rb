# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'others'
require_relative '../factbase'
require_relative '../factbase/accum'
require_relative '../factbase/syntax'
require_relative '../factbase/tallied'

# A decorator of a Factbase, that checks rules on every set.
#
# Say, you want every fact to have +foo+ property. You want any attempt
# to insert a fact without this property to lead to a runtime error. Here is how:
#
#  fb = Factbase.new
#  fb = Factbase::Rules.new(fb, '(exists foo)')
#  fb.txn do |fbt|
#    f = fbt.insert
#    f.bar = 3 # No exception here
#  end # Runtime exception here (transaction won't commit)
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Rules
  decoor(:fb)

  def initialize(fb, rules, check = Check.new(rules), uid: nil)
    raise(ArgumentError, 'The "fb" is nil') if fb.nil?
    @fb = fb
    raise(ArgumentError, 'The "rules" is nil') if rules.nil?
    @rules = rules
    raise(ArgumentError, 'The "check" is nil') if check.nil?
    @check = check
    @uid = uid
  end

  def each
    return to_enum(__method__) unless block_given?
    @fb.each do |map|
      @check.observe(map) if @check.is_a?(Later)
      yield(map)
    end
  end

  def insert
    Fact.new(@fb.insert, @check, @fb)
  end

  def query(term, maps = nil)
    Query.new(@fb.query(term, maps), @check, self)
  end

  def import(bytes)
    probe = Factbase.new
    probe.import(bytes)
    after = Factbase.new
    after.import(@fb.export)
    after.import(bytes)
    later = Later.new(@uid, @check)
    probe.query('(always)').each do |f|
      later.identifiers(f)
      @check.it(f, after)
    end
    @fb.import(bytes)
  end

  def txn
    before = @check
    later = Later.new(@uid, before)
    @check = later
    @fb.txn do |fbt|
      churn = Factbase::Churn.new
      begin
        catch(:commit) do
          yield(Factbase::Tallied.new(Factbase::Rules.new(fbt, @rules, @check, uid: @uid), churn))
        end
      ensure
        @check = before
        later.finish(churn)
      end
      unless churn.zero?
        everything = churn.deleted.positive? || churn.inserted.positive?
        fbt.query('(always)').each do |f|
          next unless later.include?(f) || everything || later.edited?
          @check.it(f, fbt)
        end
      end
    end
  ensure
    @check = before
  end

  # Fact decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Fact
    def initialize(fact, check, fb)
      @fact = fact
      @check = check
      @fb = fb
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
      k = args.first.to_s
      if k.end_with?('=')
        probe = Factbase::Accum.new(@fact, {}, false)
        probe.method_missing(*args)
        @check.it(probe, @fb)
      end
      @fact.method_missing(*args)
    end
  end

  # Query decorator.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Query
    include Enumerable
    decoor(:query)

    def initialize(query, check, fb)
      @query = query
      @check = check
      @fb = fb
    end

    def to_s
      @query.to_s
    end

    def each(fb = @fb, params = {})
      return to_enum(__method__, fb, params) unless block_given?
      @query.each(fb, params) do |f|
        yield(Fact.new(f, @check, fb))
      end
    end

    def one(fb = @fb, params = {})
      @query.one(fb, params)
    end

    def delete!(fb = @fb)
      @query.delete!(fb)
    end
  end

  # Check one fact.
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Check
    def initialize(expr)
      @expr = expr
    end

    def it(fact, fb)
      term = Factbase::Syntax.new(@expr).to_term
      result = term.evaluate(fact, [], fb)
      unless result.is_a?(TrueClass) || result.is_a?(FalseClass)
        raise(ArgumentError, "Unexpected evaluation result of type #{result.class}, must be Boolean at #{term}")
      end
      return if result
      text = (@expr.length > 32 ? "#{@expr[0..31]}..." : @expr).inspect
      failed = Check.failed(term, fact, fb)
      text = "#{failed} of the #{text}" unless failed.nil? || failed.to_s == term.to_s
      fact = Factbase::Fact.new(fact.all_properties.to_h { |name| [name, fact[name]] }.compact)
      raise(ArgumentError, "The fact doesn't match the #{text} rule: #{fact}")
    end

    def self.failed(term, fact, fb)
      return term unless term.op == :and
      term.operands.find do |operand|
        if operand.is_a?(Factbase::Term) || operand.is_a?(Factbase::TermBase)
          !operand.evaluate(fact, [], fb)
        else
          !Factbase::Boolean.new(operand.is_a?(Symbol) ? fact[operand.to_s] : operand, operand).bool?
        end
      end
    end
  end

  # Check one fact (never complaining).
  #
  # This is an internal class, it is not supposed to be instantiated directly.
  class Later
    def initialize(uid, after)
      @uid = uid
      @after = after
      @facts = Set.new
      @maps = {}.compare_by_identity
      @finished = false
    end

    # Maps exposed via #each can be changed without a fact setter.
    def observe(map)
      return if @finished
      source = map.respond_to?(:_source) ? map._source : map
      @maps[source] ||= [map, source.transform_values(&:dup)]
    end

    def edited?
      @edited
    end

    # Make every next check go to the real one, since the transaction is over
    # and a fact inserted in it may still be written to.
    def finish(churn)
      @finished = true
      edits = @maps.count { |_, (map, before)| !map.to_h.eql?(before) }
      @edited = edits.positive?
      churn.append(0, 0, edits) if @edited && churn.zero?
      @maps.clear
    end

    def it(fact, fb)
      return @after.it(fact, fb) if @finished
      a = identifiers(fact)
      @facts << a.first unless a.nil?
    end

    def include?(fact)
      a = identifiers(fact)
      a.nil? || @facts.include?(a.first)
    end

    def identifiers(fact)
      return if @uid.nil?
      a = fact[@uid]
      raise(ArgumentError, "More than one #{@uid.inspect} in the fact: #{a}") if a && a.size > 1
      a
    end
  end
end
