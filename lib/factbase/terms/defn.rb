# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# Factbase::Defn is responsible for defining new terms in the Factbase system.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Defn < Factbase::TermBase
  # Constructor.
  # @param [Array] operands Operands
  def initialize(operands)
    super()
    @operands = operands
    @defined = nil
    @factbase = nil
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] _fact The fact
  # @param [Array<Hash>] _maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Object] Term definition result
  def evaluate(_fact, _maps, fb)
    assert_args(2)
    fn = @operands[0]
    raise(ArgumentError, "A symbol expected as first argument of 'defn'") unless fn.is_a?(Symbol)
    raise(ArgumentError, "Can't use '#{fn}' name as a term") if Factbase::Term.method_defined?(fn)
    if @factbase.equal?(fb) && Factbase::Term.private_method_defined?(fn, false) \
      && @defined == Factbase::Term.instance_method(fn)
      return true
    end
    raise(ArgumentError, "Term '#{fn}' is already defined") if Factbase::Term.private_method_defined?(fn)
    raise(ArgumentError, "Term '#{fn}' is already defined") if Factbase::Term::TERMS.key?(fn)
    unless fn.match?(/\A[_a-z][a-zA-Z0-9_]*\z/)
      raise(ArgumentError, "The '#{fn}' is a bad name for a term (must match /\\A[_a-z][a-zA-Z0-9_]*\\z/)")
    end
    begin
      # rubocop:disable Security/Eval
      eval(
        "class Factbase::Term\nprivate\ndef #{fn}(fact, maps, fb)\n#{@operands[1]}\nend\nend",
        binding, __FILE__, __LINE__ - 1
      )
      @defined = Factbase::Term.instance_method(fn)
      @factbase = fb
      # rubocop:enable Security/Eval
    rescue SyntaxError => e
      raise(ArgumentError, "Cannot define the term '#{fn}', its body is not valid Ruby: #{e.message}")
    end
    true
  end
end
