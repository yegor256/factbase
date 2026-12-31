# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/exists'

require_relative '../../test__helper'

# Test for 'absent' term.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestExists < Factbase::Test
  def test_exists
    t = Factbase::Exists.new([:foo])
    assert(t.evaluate(fact('foo' => 41), [], Factbase.new))
    refute(t.evaluate(fact('bar' => 41), [], Factbase.new))
  end

  def test_reads_properties_without_loading_the_query_dispatcher
    require('open3')
    require('rbconfig')
    out, err, status = Open3.capture3(RbConfig.ruby, '-I', File.expand_path('../../../lib', __dir__), '-e', <<~RUBY)
      require 'factbase/terms/exists'
      require 'factbase/terms/absent'
      require 'factbase/terms/size'
      require 'factbase/terms/type'
      fb = Factbase.new
      row = fb.insert
      row.hours = 2
      [Factbase::Exists, Factbase::Absent, Factbase::Size, Factbase::Type].each do |op|
        puts op.new([:hours]).evaluate(row, [], fb)
      end
    RUBY
    assert_predicate(status, :success?, err)
    assert_equal(%w[true false 1 Integer], out.lines.map(&:strip))
  end

  def test_refuses_a_non_symbol_operand
    fb = Factbase.new
    fb.insert.x = 1
    e = assert_raises(RuntimeError) { fb.query('(exists 42)').each.to_a }
    assert_includes(e.message, "A symbol expected at #0, but '42' (Integer) provided", e.message)
  end
end
