# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'
require_relative 'indexed_values'

# Indexed term 'one'.
class Factbase::IndexedOne
  include Factbase::IndexedValues

  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, _fb, _params)
    operand = @term.operands.first
    return unless operand.is_a?(Symbol)
    prop = operand.to_s
    return if prop.start_with?('$')
    key = [maps.object_id, prop, @term.op]
    @idx[key] ||= { facts: [], count: 0 }
    entry = @idx[key]
    _feed(maps.to_a, entry, prop)
    maps.respond_to?(:repack) ? maps.repack(entry[:facts]) : entry[:facts]
  end

  private

  def _feed(facts, entry, prop)
    if entry[:count] > facts.size
      entry[:facts] = []
      entry[:count] = 0
    end
    return unless entry[:count] < facts.size
    facts[entry[:count]..].each do |f|
      entry[:facts] << f if column(f[prop]).size == 1
    end
    entry[:count] = facts.size
  end
end
