# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../factbase'
require_relative 'lazy_taped_array'

class Factbase::LazyTaped
  # Decorator of Hash that triggers copy-on-write.
  class LazyTapedHash
    MUTATING_METHODS = %i[
      clear
      compare_by_identity
      delete
      delete_if
      filter!
      keep_if
      merge!
      rehash
      reject!
      replace
      select!
      shift
      store
      transform_keys!
      transform_values!
      update
    ].freeze
    private_constant :MUTATING_METHODS

    # Creates a new LazyTapedHash decorator.
    # @param origin [Hash] The original hash being wrapped (not yet copied)
    # @param lazy_taped [Factbase::LazyTaped] The parent LazyTaped instance that manages copy-on-write
    # @param added [Array] Array to track object IDs of maps that have been modified
    def initialize(origin, lazy_taped, added)
      @origin = origin
      @lazy_taped = lazy_taped
      @added = added
      @copied_map = nil
    end

    # Map behind this copy-on-write view, for identifying selections.
    def _source
      current_map
    end

    def keys
      current_map.keys
    end

    # Maps the pairs of the hash, giving the block copies of the property arrays.
    # @return [Array, Enumerator] Results of the block
    def map
      return to_enum(:map) unless block_given?
      current_map.map { |pair| yield([pair[0], detached(pair[1])]) }
    end

    # Returns the values of the hash, with copies of the property arrays.
    # @return [Array] Values, so that changing an array does not touch the fact
    def values
      current_map.values.map { |value| detached(value) }
    end

    # Converts the hash to a plain one, with copies of the property arrays.
    # @return [Hash] The hash, so that changing an array does not touch the fact
    def to_h(&)
      return current_map.to_h { |key, value| [key, detached(value)] } unless block_given?
      current_map.to_h { |key, value| yield(key, detached(value)) }
    end

    def [](key)
      v = current_map[key]
      v = LazyTapedArray.new(v, key, self, @added) if v.is_a?(Array)
      v
    end

    def []=(key, value)
      ensure_copied_map
      @copied_map[key] = value
      @added.append(@copied_map.object_id)
    end

    def ensure_copied_map
      return @copied_map = @lazy_taped.get_copied_map(@origin) if @lazy_taped.finished?
      return if @copied_map
      @copied_map = @lazy_taped.get_copied_map(@origin)
    end

    def get_copied_array(key)
      ensure_copied_map
      @copied_map[key]
    end

    def tracking_id
      @copied_map ? @copied_map.object_id : @origin.object_id
    end

    def copied?
      @lazy_taped.copied?
    end

    private

    def detached(value)
      return value.map { |item| detached(item) } if value.is_a?(Array)
      value
    end

    def current_map
      ensure_copied_map if @lazy_taped.copied?
      @copied_map || @origin
    end

    def method_missing(method, *, &)
      unless method.to_s.end_with?('=', '!') || MUTATING_METHODS.include?(method)
        return current_map.__send__(method, *, &)
      end
      ensure_copied_map
      before = @copied_map.transform_values { |value| detached(value) }
      completed = false
      begin
        result = @copied_map.__send__(method, *, &)
        completed = true
      ensure
        @added.append(@copied_map.object_id) if !completed && !@copied_map.eql?(before)
      end
      journal(result, before)
    end

    # Journal a mutation once it has changed the map.
    #
    # A mutator without a block, like +transform_values!+, defers the write to
    # the enumerator it returns, so the comparison happens when that enumerator
    # is consumed, not when it is created.
    #
    # @param [Object] result What the mutator returned
    # @param [Hash] before The map as it was before the mutator was called
    # @return [Object] The same result
    def journal(result, before)
      append = -> { @added.append(@copied_map.object_id) unless @copied_map.eql?(before) }
      return result.tap { append.call } unless result.is_a?(Enumerator)
      Enumerator.new(result.size) do |y|
        result.each { |*item| y.yield(*item) }
      ensure
        append.call
      end
    end

    def respond_to_missing?(method, include_private = false)
      current_map.respond_to?(method, include_private)
    end
  end
end
