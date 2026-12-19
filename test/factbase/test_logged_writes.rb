# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'loog'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/logged'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestLoggedWrites < Factbase::Test
  def test_reports_a_size_change_while_yielding_matches
    log = Loog::Buffer.new
    base = Factbase.new
    base.insert.id = 1
    logged = Factbase::Logged.new(base, log)
    assert_equal(1, logged.query('(always)').each { base.query('(always)').delete! })
    assert_includes(log.to_s, 'Found 1 fact(s) by (always)')
    assert_includes(log.to_s, 'scope size changed from 1 to 0')
    base.insert.id = 2
    logged.query('(eq id 2)').each { base.insert.id = 3 }
    assert_includes(log.to_s, 'scope size changed from 1 to 2')
    assert_equal([2, 3], logged.query('(always)').map(&:id))
    assert_includes(log.to_s, 'Found 2/2 fact(s)')
  end

  def test_logs_a_write_through_a_query
    log = Loog::Buffer.new
    fb = Factbase::Logged.new(Factbase.new, log)
    fb.insert.foo = 1
    fb.query('(exists foo)').each { |f| f.bar = 7 }
    assert_includes(log.to_s, "Set 'bar' to 7")
  end
end
