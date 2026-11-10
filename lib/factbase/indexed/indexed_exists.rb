# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'keyed'

# Indexed term 'exists'.
# The @idx[key] structure:
# {
#   count: Integer (number of facts already processed),
#   facts: Array (facts found),
# }
class Factbase::IndexedExists
  include Factbase::Keyed

  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, _fb, _params)
    operand = @term.operands.first
    return unless operand.is_a?(Symbol)
    operand = operand.to_s
    return if operand.start_with?('$')
    key = [the_key(maps), operand, @term.op]
    @idx[key] = { facts: [], count: 0 } if @idx[key].nil?
    entry = @idx[key]
    _feed(maps.to_a, entry, operand)
    maps.respond_to?(:repack) ? maps.repack(entry[:facts]) : entry[:facts]
  end

  private

  def _feed(facts, entry, operand)
    if entry[:count] > facts.size
      entry[:facts] = []
      entry[:count] = 0
    end
    return unless entry[:count] < facts.size
    facts[entry[:count]..].each do |m|
      v = m[operand]
      entry[:facts] << m unless v.nil? || (v.is_a?(Array) && v.empty?)
    end
    entry[:count] = facts.size
  end
end
