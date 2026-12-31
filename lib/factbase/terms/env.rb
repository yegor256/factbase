# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# The `Factbase::Env` class is used to evaluate terms based on environment variables.
# It retrieves the value of an environment variable or returns a default value if the variable is not set.
class Factbase::Env < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [String] The value of the environment variable or the default
  def evaluate(fact, maps, fb)
    assert_args(2)
    n = _values(0, fact, maps, fb)
    return if n.nil?
    name = n[0]
    raise(ArgumentError, "A string is expected as first argument of 'env'") unless name.is_a?(String)
    name = name.encode(Encoding::UTF_8) unless name.encoding.ascii_compatible?
    value = ENV.fetch(name, nil)
    if value.nil? || value.empty?
      d = _values(1, fact, maps, fb)
      return if d.nil?
      d[0].to_s
    else
      value
    end
  end
end
