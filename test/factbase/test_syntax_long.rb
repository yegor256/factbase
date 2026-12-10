# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase/syntax'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSyntaxLong < Factbase::Test
  def test_reads_a_long_string_literal_without_copying_its_prefix
    n = 10_000
    assert_operator(allocations("(eq foo '#{'x' * n}')"), :<, n * 3 / 2, 'the literal is copied on every character')
  end

  def test_reads_a_long_symbol_without_copying_its_prefix
    n = 10_000
    assert_operator(allocations("(eq foo #{'x' * n})"), :<, n * 3 / 2, 'the symbol is copied on every character')
  end

  private

  def allocations(query)
    Factbase::Syntax.new('(eq foo 42)').to_term
    GC.stat(:total_allocated_objects).then do |before|
      Factbase::Syntax.new(query).to_term
      GC.stat(:total_allocated_objects) - before
    end
  end
end
