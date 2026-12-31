# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'others'
require_relative '../factbase'

# Accumulator of props, a decorator of +Factbase::Fact+.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Accum
  SCALARS = [Float, Integer, String, Time, TrueClass, FalseClass].freeze

  # Ctor.
  # @param [Factbase::Fact] fact The fact to decorate
  # @param [Hash] props Hash of props that were set
  # @param [Boolean] pass TRUE if all "set" operations must go through, to the +fact+
  def initialize(fact, props, pass)
    @fact = fact
    @props = props
    @pass = pass
  end

  def to_s
    "#{@fact} + #{@props}"
  end

  def all_properties
    @fact.all_properties | @props.keys
  end

  # Original map behind the decorated fact.
  def _source
    @fact._source
  end

  others do |*args|
    k = args[0].to_s
    if k.end_with?('=')
      kk = k[0..-2]
      raise(ArgumentError, "Prohibited prop name '#{kk}'") if self.class.public_method_defined?(kk)
      args[1] = -args[1] if args[1].is_a?(String)
      @fact.method_missing(*args) if @pass
      v = args[1]
      v = v.getutc if v.is_a?(Time)
      @props[kk] = [] if @props[kk].nil?
      @props[kk] << v
    elsif k == '[]'
      kk = args[1].to_s
      vv = []
      vvv = @fact.method_missing(*args)
      vvv = [vvv] if SCALARS.any? { |t| vvv.is_a?(t) }
      vvv = [vvv] unless vvv.nil? || vvv.respond_to?(:to_a)
      vv += vvv.to_a unless vvv.nil?
      vv += @props[kk] unless @pass || @props[kk].nil?
      if vv.empty?
        @props[kk].nil? ? nil : @props[kk]
      else
        vv
      end
    elsif @props[k].nil?
      @fact.public_send(*args)
    else
      @props[k][0]
    end
  end
end
