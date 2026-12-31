# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'date'
require 'ellipsized'
require 'time'
require_relative '../factbase'
require_relative 'fact'
require_relative 'term'

# Syntax parser.
#
# This is an internal class, it is not supposed to be instantiated directly.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Syntax
  # If the syntax is broken.
  class Broken < StandardError; end

  MAX_LENGTH = 200

  # Ctor.
  #
  # The class provided as the +term+ argument must have a constructor that accepts
  # an operator, operands array, and a keyword argument fb. Also, it must be
  # a child of +Factbase::Term+.
  #
  # @param [String] query The query, for example "(eq id 42)"
  def initialize(query)
    @query = query
  end

  # Convert it to a term.
  # @return [Term] The term detected
  def to_term
    @to_term ||=
      begin
        t = build
        t = t.simplify if t.respond_to?(:simplify)
        t
      end
  rescue StandardError, SystemStackError => e
    raise(Broken, "#{e.message.ellipsized(MAX_LENGTH)} in #{@query.inspect.ellipsized(MAX_LENGTH)}")
  end

  private

  # Convert it to a term.
  # @return [Term] The term detected
  def build
    @tokens ||= to_tokens
    raise(StandardError, 'No tokens') if @tokens.empty?
    @ast ||= to_ast(@tokens, 0)
    if @ast[1] != @tokens.size
      token = @tokens[@ast[1]]
      pos = @offsets[@ast[1]]
      raise(StandardError, "Unexpected closing parenthesis at character #{pos}") if token == :')'
      raise(
        ArgumentError,
        "Too many terms: unexpected token '#{token}' at character #{pos} (#{@ast[1]} != #{@tokens.size})"
      )
    end
    t = @ast[0]
    raise(StandardError, 'No terms found in the AST') if t.nil?
    raise(ArgumentError, "#{t.class.name} is not an instance of Term") unless t.is_a?(Factbase::Term)
    t
  end

  # Reads the stream of tokens, starting at the +at+ position. If the
  # token at the position is not a literal (like 42 or "Hello") but a term,
  # the function recursively calls itself.
  #
  # The function returns a two-element array, where the first element
  # is the term/literal and the second one is the position where the
  # scanning should continue.
  #
  # @param [Array] tokens Array of tokens
  # @param [Integer] at Position to start parsing from
  # @return [Array<Factbase::Term,Integer>] The term detected and ending position
  def to_ast(tokens, at)
    raise(StandardError, "Unexpected closing parenthesis at character #{@offsets[at]}") if tokens[at] == :')'
    return [tokens[at], at + 1] unless tokens[at] == :'('
    open = at
    at += 1
    raise(StandardError, "Unclosed parenthesis at character #{@offsets[open]}") if tokens[at].nil?
    op = tokens[at]
    raise(StandardError, "Unexpected closing parenthesis at character #{@offsets[at]}") if op == :')'
    operands = []
    at += 1
    loop do
      raise(StandardError, "Unclosed parenthesis at character #{@offsets[open]}") if tokens[at].nil?
      break if tokens[at] == :')'
      (operand, at1) = to_ast(tokens, at)
      raise(StandardError, "Stuck at character #{@offsets[at]}") if at == at1
      raise(StandardError, "Jump back at character #{@offsets[at]}") if at1 < at
      at = at1
      operands << operand
      break if tokens[at] == :')'
    end
    [Factbase::Term.new(op, operands), at + 1]
  end

  # Turns a query into an array of tokens.
  # @return [Array] Array of tokens
  def to_tokens
    list = []
    offsets = []
    acc = ''
    start = nil
    quotes = ['\'', '"']
    spaces = [' ', '(', ')', "\n", "\t", "\r"]
    breaks = ["\n", "\r"]
    opener = nil
    comment = false
    closed = false
    @query.to_s.chars.each_with_index do |c, idx|
      comment = true if opener.nil? && c == '#'
      comment = false if comment && breaks.include?(c)
      next if comment
      if closed
        closed = false
        unless spaces.include?(c) || c == '('
          raise(ArgumentError, "Text is glued to a closing quote (#{list.last.inspect}#{c})")
        end
      end
      if quotes.include?(c)
        slashes = acc[/\\*\z/].length
        if !opener.nil? && slashes.odd?
          acc = acc[0..-2]
        elsif opener.nil?
          opener = c
        elsif opener == c
          acc = acc[0..-((slashes / 2) + 1)]
          opener = nil
          list << (acc + c)
          offsets << start
          acc = ''
          start = nil
          closed = true
          next
        end
      end
      if opener
        start ||= idx
        acc += c
        next
      end
      if !acc.empty? && spaces.include?(c)
        list << acc
        offsets << start
        acc = ''
        start = nil
      end
      case c
      when '('
        list << :'('
        offsets << idx
      when ')'
        list << :')'
        offsets << idx
      when ' ', "\n", "\t", "\r"
        next
      else
        start ||= idx
        acc += c
      end
    end
    raise(StandardError, 'String not closed') unless opener.nil?
    unless acc.empty?
      list << acc
      offsets << start
    end
    @offsets = offsets
    list.map do |t|
      if t.is_a?(Symbol)
        t
      elsif t.start_with?('\'', '"')
        raise(ArgumentError, 'String literal is not closed') if t.length < 2
        t[1..-2].freeze
      elsif t.match?(/^(\+|-)?[0-9]+$/)
        Integer(t, 10)
      elsif t.match?(/^[+-]?[0-9]+(\.[0-9]+([eE][+-]?[0-9]+)?|[eE][+-]?[0-9]+)$/)
        f = Float(t)
        if f.infinite? || (f.zero? && t.split(/e/i).first.match?(/[1-9]/))
          raise(ArgumentError, "The float literal #{t} is out of range")
        end
        f
      elsif t.match?(/^-?[0-9]{4,}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$/)
        Date.iso8601(t, Date::GREGORIAN)
        Time.iso8601(t).utc
      elsif t == 'true'
        true
      elsif t == 'false'
        false
      else
        raise(ArgumentError, "Wrong symbol format (#{t})") unless t.match?(/^\$?[_a-z][a-zA-Z0-9_]*$/)
        t.to_sym
      end
    end
  end
end
