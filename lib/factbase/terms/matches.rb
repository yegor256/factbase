# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative 'base'

# Matches term.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Matches < Factbase::TermBase
  ANCHORS = { '^' => '\\A', '$' => '\\z' }.freeze

  def initialize(operands)
    super()
    @operands = operands
    @regexps = {}
  end

  # Evaluate term on a fact.
  # @param [Factbase::Fact] fact The fact
  # @param [Array<Hash>] maps All maps available
  # @param [Factbase] fb Factbase to use for sub-queries
  # @return [Boolean] True if any value matches the regexp, false otherwise
  def evaluate(fact, maps, fb)
    assert_args(2)
    str = _values(0, fact, maps, fb)
    return false if str.nil?
    re = _values(1, fact, maps, fb)
    raise(RuntimeError, 'Regexp is nil') if re.nil?
    raise(RuntimeError, 'Exactly one regexp is expected') unless re.size == 1
    _search(str, regexp(re[0]))
  end

  private

  def _search(values, rx)
    failure = nil
    comparable = false
    values.each do |v|
      begin
        answer = matched(v, rx)
      rescue RuntimeError => e
        failure ||= e
        next
      end
      comparable = true
      return true if answer
    end
    raise(failure) unless comparable || failure.nil?
    false
  end

  def matched(value, rx)
    matches?(value, rx)
  rescue NoMethodError, ArgumentError, EncodingError => e
    raise(
      RuntimeError,
      "Cannot match #{value.inspect} (#{value.class}) with #{rx.inspect} using (matches): #{e.message}"
    )
  end

  def matches?(value, rx)
    value.match?(rx)
  rescue Encoding::CompatibilityError
    raise if [value.encoding, rx.encoding].include?(Encoding::BINARY)
    value.encode(rx.fixed_encoding? ? rx.encoding : Encoding::UTF_8).match?(rx)
  end

  def regexp(pattern)
    key = pattern.to_s
    rx = @regexps[key] || Regexp.new(anchored(key))
    @regexps[key] = rx if @operands[1].is_a?(String)
    rx
  rescue RegexpError => e
    raise(RuntimeError, "Invalid regexp '#{key}': #{e.message}")
  end

  def anchored(source)
    unless source.encoding.ascii_compatible?
      return anchored(source.encode(Encoding::UTF_8)).encode(source.encoding)
    end
    depth = 0
    escaped = false
    property = false
    name = nil
    lead = nil
    source.each_char.map do |c|
      first = lead
      lead = nil
      if name
        name = nil if c == name
      elsif first == :angle && !'=!'.include?(c)
        name = '>'
      elsif property
        property = c != '}'
      elsif escaped
        escaped = false
        property = c.casecmp?('p')
      elsif c == '\\'
        escaped = true
      elsif first == :query && c == '<'
        lead = :angle
      elsif first == :query && c == "'"
        name = c
      elsif first == :paren && c == '?'
        lead = :query
      elsif depth.zero? && c == '('
        lead = :paren
      elsif first == :open && c == '^'
        lead = :caret
      elsif first && c == ']'
        next c
      elsif c == '['
        depth += 1
        lead = :open
      elsif c == ']' && depth.positive?
        depth -= 1
      elsif depth.zero? && ANCHORS.key?(c)
        next ANCHORS[c]
      end
      c
    end.join
  end
end
