# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# This class represents a specialized 'sum' term.
# This term calculates the sum of values for a specified key.
class Factbase::Sum < Factbase::TermBase
  SIGNIFICAND_SCALE = 1 << 53
  SIGNIFICAND_BITS = 52
  MIN_NORMAL_EXPONENT = -1022
  MIN_SUBNORMAL_EXPONENT = -1074
  MAX_EXPONENT = 1023

  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @op = :sum
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] _fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] _fb Factbase to use for sub-queries
  # @return [Integer, Float] The sum of values for the specified key across all maps,
  #   a Float if any of the values is a Float
  def evaluate(_fact, maps, _fb)
    assert_args(1)
    key = @operands[0]
    raise(ArgumentError, "A symbol is expected, but '#{key}' provided") unless key.is_a?(Symbol)
    total = 0
    special = nil
    buckets = nil
    name = key.to_s
    maps.each do |map|
      values = map[name]
      next if values.nil?
      values = [values] unless values.respond_to?(:to_a)
      values.each do |value|
        unless value.is_a?(Integer) || value.is_a?(Float)
          raise(ArgumentError, "The value '#{value}' of the '#{key}' property is not a number, can't sum it up")
        end
        if value.is_a?(Integer)
          total += value
        else
          special = classify(special, value)
          buckets = accumulate(buckets, value) if special.nil?
        end
      end
    end
    finalize(total, special, buckets)
  end

  private

  def classify(current, value)
    return :nan if current == :nan || value.nan?
    if value.infinite?
      infinity = value.positive? ? :positive_infinity : :negative_infinity
      return current.nil? || current == infinity ? infinity : :nan
    end
    current
  end

  def accumulate(buckets, value)
    return buckets || {} if value.zero?
    buckets ||= {}
    fraction, exponent = Math.frexp(value)
    bucket = exponent - 53
    updated = (buckets[bucket] || 0) + (fraction * SIGNIFICAND_SCALE).truncate
    if updated.zero?
      buckets.delete(bucket)
    else
      buckets[bucket] = updated
    end
    buckets
  end

  def finalize(integer, special, buckets)
    case special
    when :nan
      Float::NAN
    when :positive_infinity
      Float::INFINITY
    when :negative_infinity
      -Float::INFINITY
    else
      return integer if buckets.nil?
      return Float(integer) if buckets.empty?
      minimum = buckets.keys.min
      base = integer.zero? ? minimum : [minimum, 0].min
      total = integer.zero? ? 0 : (integer << (-base))
      buckets.each do |exponent, mantissa|
        total += mantissa << (exponent - base)
      end
      return 0.0 if total.zero?
      quantize(total, base)
    end
  end

  def quantize(total, base)
    sign = total.negative? ? -1 : 1
    magnitude = total.abs
    width = magnitude.bit_length - 1
    exponent = width + base
    if exponent < MIN_NORMAL_EXPONENT
      shift = MIN_SUBNORMAL_EXPONENT - base
      result = Math.ldexp(Float(shift <= 0 ? (magnitude << (-shift)) : (magnitude >> shift)), MIN_SUBNORMAL_EXPONENT)
      return sign.negative? ? -result : result
    end
    quotient = rescale(magnitude, width - SIGNIFICAND_BITS)
    if quotient >= SIGNIFICAND_SCALE
      quotient >>= 1
      exponent += 1
    end
    return sign.negative? ? -Float::INFINITY : Float::INFINITY if exponent > MAX_EXPONENT
    result = Math.ldexp(Float(quotient), exponent - SIGNIFICAND_BITS)
    sign.negative? ? -result : result
  end

  def rescale(magnitude, shift)
    return magnitude << (-shift) if shift <= 0
    half = 1 << (shift - 1)
    quotient = magnitude >> shift
    remainder = magnitude & ((1 << shift) - 1)
    quotient += 1 if remainder > half || (remainder == half && quotient.odd?)
    quotient
  end
end
