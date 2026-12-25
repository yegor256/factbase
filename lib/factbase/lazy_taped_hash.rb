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

    # Register a lookup table before handing the map to a caller. Its arrays
    # report writes to the same recorder as the map itself.
    def watch(table)
      @added = Invalidating.new(@added, table)
    end

    # Forward each recorded write, including repeated writes to the same row.
    class Invalidating
      def initialize(added, table)
        @added = added
        @table = table
      end

      def append(id)
        @table.clear
        @added.append(id)
      end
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
      value.is_a?(Array) ? value.dup : value
    end

    def current_map
      ensure_copied_map if @lazy_taped.copied?
      @copied_map || @origin
    end

    def method_missing(method, *, &)
      completed = false
      mutating = method.to_s.end_with?('=', '!') || MUTATING_METHODS.include?(method)
      ensure_copied_map if mutating
      before = @copied_map.transform_values { |value| value.is_a?(Array) ? value.dup : value } if mutating
      current_map.__send__(method, *, &).tap { completed = true }
    ensure
      @added.append(@copied_map.object_id) if mutating && @copied_map && (completed || !@copied_map.eql?(before))
    end

    def respond_to_missing?(method, include_private = false)
      current_map.respond_to?(method, include_private)
    end
  end
end
