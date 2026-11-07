# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../factbase'

# Indexed term 'absent'.
class Factbase::IndexedAbsent
  def initialize(term, idx)
    @term = term
    @idx = idx
  end

  def predict(maps, _fb, _params)
    prop = @term.operands[0].to_s
    key = [(maps.respond_to?(:index_key) ? maps.index_key : maps.object_id), prop, @term.op]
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
      v = f[prop]
      entry[:facts] << f if v.nil? || (v.is_a?(Array) && v.empty?)
    end
    entry[:count] = facts.size
  end
end
