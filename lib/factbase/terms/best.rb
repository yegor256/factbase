# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# The 'best' term evaluates the best value for a given key.
class Factbase::Best
  def initialize(&block)
    @criteria = block
  end

  def evaluate(key, maps)
    raise(ArgumentError, "A symbol is expected, but #{key} provided") unless key.is_a?(Symbol)
    best = nil
    maps.each do |m|
      vv = m[key.to_s]
      next if vv.nil?
      vv = [vv] unless vv.respond_to?(:to_a)
      vv.each do |v|
        if best.nil?
          best = v
          next
        end
        begin
          best = v if @criteria.call(comparable(v), comparable(best))
        rescue ArgumentError, TypeError, NoMethodError
          values =
            [v, best].map do |item|
              "'#{item.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)}' (#{item.class})"
            end
          raise(ArgumentError, "Can't compare #{values.first} with #{values.last} in the '#{key}' property")
        end
      end
    end
    best
  end

  private

  # Compare characters while keeping the winning value in its original encoding.
  def comparable(value)
    return value unless value.is_a?(String) && value.encoding != Encoding::UTF_8
    value.encode(Encoding::UTF_8)
  rescue EncodingError
    value
  end
end
