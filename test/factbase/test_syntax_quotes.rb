# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../lib/factbase'
require_relative '../../lib/factbase/syntax'
require_relative '../../lib/factbase/term'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestSyntaxQuotes < Factbase::Test
  def test_keeps_a_quote_of_the_other_kind_inside_a_literal
    fb = Factbase.new
    fb.insert.foo = "Jeff's"
    assert_equal(1, fb.query('(eq foo "Jeff\'s")').each.to_a.size)
  end

  def test_does_not_split_a_literal_with_two_intruding_quotes
    fb = Factbase.new
    fb.insert.foo = 'a" "b'
    assert_equal(1, fb.query(%q{(eq foo 'a" "b')}).each.to_a.size)
  end

  def test_finds_a_value_ending_in_backslashes_by_its_printed_query
    ['dir\\', 'dir\\\\'].each do |v|
      fb = Factbase.new
      fb.insert.path = v
      q = Factbase::Term.new(:eq, [:path, v]).to_s
      assert_equal(1, fb.query(q).each.to_a.size, "the value #{v.inspect} is not found by #{q}")
    end
  end

  def test_reads_a_multibyte_character_that_ends_in_a_backslash_byte
    { 'Shift_JIS' => 'ソ', 'Big5' => '許' }.each do |enc, c|
      assert_equal(0x5c, c.encode(enc).getbyte(-1), "#{c} does not end in 0x5C in #{enc}")
      {
        "(eq x \"#{c}\")" => c,
        "(eq x '#{c}')" => c,
        "(eq x '#{c}\\\\')" => "#{c}\\",
        "(eq x '#{c}\\'')" => "#{c}'"
      }.each do |q, v|
        assert_equal(v.encode(enc), Factbase::Syntax.new(q.encode(enc)).to_term.operands[1], "#{q} in #{enc}")
      end
    end
  end
end
