# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

$stdout.sync = true

require 'simplecov'
require 'simplecov-cobertura'
unless Coverage.running? || ENV['PICKS'] || ARGV.include?('--no-cov')
  SimpleCov.command_name('test')
  SimpleCov.formatter = SimpleCov::Formatter::MultiFormatter.new(
    [
      SimpleCov::Formatter::HTMLFormatter,
      SimpleCov::Formatter::CoberturaFormatter
    ]
  )
  SimpleCov.start do
    coverage(:line) do
      minimum 95
      minimum 90, per: :file
    end
    skip 'Rakefile'
    skip 'test/'
    skip 'vendor/'
    skip 'target/'
    cover('*.rb') { |file| !file.not_loaded? }
  end
end

require 'minitest/autorun'
require 'minitest/reporters'
Minitest::Reporters.use!([Minitest::Reporters::SpecReporter.new])
Minitest.load(:minitest_reporter)

require_relative '../lib/factbase'

# Default methods for all tests.
class Factbase::Test < Minitest::Test
  def fact(map = {})
    require_relative('../lib/factbase/fact')
    Factbase::Fact.new(map)
  end
end
