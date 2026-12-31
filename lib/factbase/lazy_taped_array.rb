# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../factbase'

class Factbase::LazyTaped
  # Decorator of Array that triggers copy-on-write.
  class LazyTapedArray
    include Enumerable

    # Creates a new lazy array wrapper.
    # @param origin [Array] The original array to wrap
    # @param key [String] The key in the parent hash where this array is stored
    # @param taped_hash [LazyTapedHash] The parent hash wrapper that owns this array
    # @param added [Array] Accumulator for tracking object IDs of modified facts
    def initialize(origin, key, taped_hash, added)
      @origin = origin
      @key = key.is_a?(String) ? -key : key
      @retained = taped_hash.retain(@key)
      @taped_hash = taped_hash
      @added = added
    end

    def each
      return to_enum(__method__) unless block_given?
      current_array.each { |item| yield(value(item)) }
      self
    end

    def [](idx)
      value(current_array[idx])
    end

    def size
      current_array.size
    end

    def to_a
      current_array.map { |item| value(item) }
    end

    def any?(*pattern)
      return current_array.any? { |item| pattern.first.public_send(:===, value(item)) } unless pattern.empty?
      return current_array.any? unless block_given?
      current_array.any? { |item| yield(value(item)) }
    end

    def <<(item)
      @taped_hash.ensure_copied_map
      edit { |array| array << item }
    end

    def uniq!
      return if current_array.uniq.size == current_array.size
      @taped_hash.ensure_copied_map
      edit(&:uniq!)
    end

    private

    def edit
      array = current_array
      yield(array).tap do
        @added.append(@taped_hash.tracking_id) if array.equal?(@taped_hash.get_copied_array(@key))
      end
    end

    def current_array
      return @origin unless @taped_hash.copied?
      installed = @taped_hash.get_copied_array(@key)
      return installed if @taped_hash.restored? && installed.is_a?(Array)
      @retained ? @retained.fetch(@key) : @origin
    end

    def value(item)
      item.is_a?(String) ? -item : item
    end
  end
end
