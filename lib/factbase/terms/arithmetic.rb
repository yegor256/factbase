# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# Factbase::Arithmetic is a class for performing arithmetic operations.
class Factbase::Arithmetic < Factbase::TermBase
  # Constructor.
  # @param [Symbol] operation The arithmetic operation (e.g., :+, :-, :*, :quo)
  # @param [Array] operands Operands
  def initialize(operation, operands)
    super()
    @op = operation
    @operands = operands
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Object] The result of the arithmetic operation
  def evaluate(fact, maps, fb)
    assert_args(2)
    lefts = _values(0, fact, maps, fb)
    return if lefts.nil?
    raise(ArgumentError, 'Too many values at first position, one expected') unless lefts.size == 1
    rights = _values(1, fact, maps, fb)
    return if rights.nil?
    raise(ArgumentError, 'Too many values at second position, one expected') unless rights.size == 1
    v = lefts[0]
    r = rights[0]
    if v.is_a?(Time) && r.is_a?(String)
      r = decoded(r)
      (num, units, *rest) = r.split
      raise(ArgumentError, "Duration '#{r}' must be just a number and a unit") unless rest.empty?
      begin
        raise(ArgumentError, 'underscores are not allowed') if num.to_s.include?('_')
        num = Integer(num, 10)
      rescue ArgumentError, TypeError
        raise(ArgumentError, "Amount '#{num}' in '#{r}' must be a whole number")
      end
      r =
        case units
        when 'seconds', 'second'
          num
        when 'minutes', 'minute'
          num * 60
        when 'hours', 'hour'
          num * 60 * 60
        when 'days', 'day'
          num * 60 * 60 * 24
        when 'weeks', 'week'
          num * 60 * 60 * 24 * 7
        else
          raise(ArgumentError, "Unknown time unit '#{units}' in '#{r}'")
        end
    end
    if misplaced?(v, r)
      raise(
        ArgumentError,
        "A Time can only be on the left of 'plus' or 'minus', while " \
        "'#{{ '+': 'plus', '-': 'minus', '*': 'times', quo: 'div' }[@op]}' got " \
        "#{v.inspect} (#{v.class}) and #{r.inspect} (#{r.class})"
      )
    end
    raise(ArgumentError, 'Cannot divide by zero') if @op == :quo && r.is_a?(Numeric) && r.zero?
    if mixed?(v, r) || mixed?(r, v)
      float = v.is_a?(Float) ? v : r
      return float * (v.negative? || r.negative? ? -1 : 1) if float.zero? && %i[* quo].include?(@op)
      exact = Rational(v).__send__(@op, Rational(r))
      return exact.numerator.fdiv(exact.denominator)
    end
    v.__send__(@op, r)
  end

  private

  def mixed?(integer, other)
    integer.is_a?(Integer) && integer.abs.bit_length > Float::MANT_DIG && other.is_a?(Float) && other.finite?
  end

  def misplaced?(left, right)
    return false unless [left, right].any?(Time)
    return true unless left.is_a?(Time)
    @op != :- && (@op != :+ || right.is_a?(Time))
  end
end
