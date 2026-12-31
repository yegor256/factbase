# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'decoor'
require_relative '../factbase'

# A decorator of an Array with HashMaps, that records facts that have been touched,
# using their +object_id+.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::Taped
  def initialize(origin, inserted: [], deleted: [], added: [])
    @origin = origin
    @inserted = inserted
    @deleted = deleted
    @added = added
  end

  def inserted
    @inserted.uniq
  end

  def deleted
    @deleted.uniq
  end

  def added
    @added.uniq
  end

  def find_by_object_id(oid)
    @origin.find { |m| m.object_id == oid }
  end

  def size
    @origin.size
  end

  def empty?
    @origin.empty?
  end

  def <<(map)
    @origin << map
    @inserted.append(map.object_id)
  end

  def each
    return to_enum(__method__) unless block_given?
    @origin.each do |m|
      yield(TapedHash.new(m, @added))
    end
  end

  def delete_if
    @origin.delete_if do |m|
      r = yield(m)
      @deleted.append(m.object_id) if r
      r
    end
  end

  def to_a
    @origin.to_a
  end

  def repack(other)
    Factbase::Taped.new(other, inserted: @inserted, deleted: @deleted, added: @added)
  end

  def &(other)
    guard(other)
    if other == [] || @origin.empty?
      return Factbase::Taped.new([], inserted: @inserted, deleted: @deleted, added: @added)
    end
    join(other, &:&)
  end

  def |(other)
    guard(other)
    return Factbase::Taped.new(to_a, inserted: @inserted, deleted: @deleted, added: @added) if other == []
    return Factbase::Taped.new(other, inserted: @inserted, deleted: @deleted, added: @added) if @origin.empty?
    join(other, &:|)
  end

  # Decorator of Hash.
  class TapedHash
    decoor(:origin)

    def initialize(origin, added)
      @origin = origin
      @added = added
    end

    # Map behind this tracked view, for identifying selections.
    def _source
      @origin
    end

    def keys
      @origin.keys
    end

    def map(&)
      @origin.map(&)
    end

    def sort(&)
      @origin.sort(&)
    end

    def [](key)
      v = @origin[key]
      v = TapedArray.new(v, @origin.object_id, @added) if v.is_a?(Array)
      v
    end

    def []=(key, value)
      @origin[key] = value
      @added.append(@origin.object_id)
    end
  end

  # Decorator of Array.
  class TapedArray
    def initialize(origin, oid, added)
      @origin = origin
      @oid = oid
      @added = added
    end

    def each
      return to_enum(__method__) unless block_given?
      @origin.each { |item| yield(value(item)) }
      self
    end

    def [](*)
      item = @origin[*]
      item.is_a?(Array) ? item.map { |i| value(i) } : value(item)
    end

    def to_a
      @origin.map { |item| value(item) }
    end

    def any?(*pattern, &)
      to_a.any?(*pattern, &)
    end

    def <<(item)
      @origin << item
      @added.append(@oid)
      self
    end

    def uniq!
      changed = @origin.uniq!
      @added.append(@oid) unless changed.nil?
      changed
    end

    private

    # A value of the array, frozen when it is a string.
    # @param [Object] item The value as it is stored
    # @return [Object] The value to give to a caller
    def value(item)
      item.is_a?(String) ? -item : item
    end
  end

  private

  def guard(other)
    raise(ArgumentError, 'Cannot join with another Taped') if other.respond_to?(:inserted)
    raise(ArgumentError, 'Can only join with array') unless other.is_a?(Array)
  end

  def join(other)
    guard(other)
    Factbase::Taped.new(yield(@origin.to_a, other.to_a), inserted: @inserted, deleted: @deleted, added: @added)
  end
end
