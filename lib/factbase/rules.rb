# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require 'others'
require_relative '../factbase'
require_relative '../factbase/accum'
require_relative '../factbase/syntax'
require_relative '../factbase/tallied'
require_relative 'enumerated'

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
  include Factbase::Enumerated

  def initialize(fb, rules, check = Check.new(rules), uid: nil)
    raise(ArgumentError, 'The "fb" is nil') if fb.nil?
    @fb = fb
    raise(ArgumentError, 'The "rules" is nil') if rules.nil?
    @rules = rules
    raise(ArgumentError, 'The "check" is nil') if check.nil?
    @check = check
    @uid = uid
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
    later = Later.new(@uid, @check)
    @fb.txn do |fbt|
      churn = Factbase::Churn.new
      begin
        catch(:commit) do
          yield(Factbase::Tallied.new(Factbase::Rules.new(fbt, @rules, later, uid: @uid), churn))
        end
      ensure
        later.finish
      end
      unless churn.zero?
        everything = churn.deleted.positive? || churn.inserted.positive?
        fbt.query('(always)').each do |f|
          next unless later.include?(f) || everything
          @check.it(f, fbt)
        end
      end
    end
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

    def delete!(fb = @fb, guards: [])
      guards += [method(:validate)] unless @check.is_a?(Later) && @check.active?
      return @query.delete!(fb) if guards.empty?
      @query.delete!(fb, guards:)
    end

    private

    def validate(remaining)
      after = Factbase.new(remaining)
      after.each do |map|
        @check.it(Factbase::Accum.new(Factbase::Fact.new(map), {}, false), after) { remaining }
      end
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
      maps = block_given? ? yield : []
      result = term.evaluate(fact, maps, fb)
      unless result.is_a?(TrueClass) || result.is_a?(FalseClass)
        raise(ArgumentError, "Unexpected evaluation result of type #{result.class}, must be Boolean at #{term}")
      end
      return if result
      text = (@expr.length > 32 ? "#{@expr[0..31]}..." : @expr).inspect
      failed = Check.failed(term, fact, fb, maps)
      text = "#{failed} of the #{text}" unless failed.nil? || failed.to_s == term.to_s
      fact = Factbase::Fact.new(fact.all_properties.to_h { |name| [name, fact[name]] }.compact)
      raise(ArgumentError, "The fact doesn't match the #{text} rule: #{fact}")
    end

    def self.failed(term, fact, fb, maps = [])
      return term unless term.op == :and
      term.operands.find do |operand|
        if operand.is_a?(Factbase::Term) || operand.is_a?(Factbase::TermBase)
          !operand.evaluate(fact, maps, fb)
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
      @finished = false
    end

    # Make every next check go to the real one, since the transaction is over
    # and a fact inserted in it may still be written to.
    def active?
      !@finished
    end

    def finish
      @finished = true
    end

    def it(fact, fb, &)
      return @after.it(fact, fb, &) if @finished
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
