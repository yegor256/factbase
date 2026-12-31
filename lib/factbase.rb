# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'English'
require 'json'
require 'yaml'

# A factbase, which essentially is a NoSQL one-table in-memory database
# with a Lisp-ish query interface.
#
# This class is an entry point to a factbase. For example, this is how you
# add a new "fact" to a factbase, then put two properties into it, and then
# find this fact with a simple search.
#
#  fb = Factbase.new
#  f = fb.insert # new fact created
#  f.name = 'Jeff Lebowski'
#  f.age = 42
#  found = fb.query('(gt 20 age)').each.to_a[0]
#  assert(found.age == 42)
#
# Every fact is a key-value hash map. Every value is a non-empty set of values.
# Consider this example of creating a factbase with a single fact inside:
#
#  fb = Factbase.new
#  f = fb.insert
#  f.name = 'Jeff'
#  f.name = 'Walter'
#  f.age = 42
#  f.age = 'unknown'
#  f.place = 'LA'
#  puts f.to_json
#
# This will print the following JSON:
#
#  {
#    'name': ['Jeff', 'Walter'],
#    'age': [42, 'unknown'],
#    'place': 'LA'
#  }
#
# Value sets, as you can see, allow data of different types. However, there
# are six allowed types: Integer, Float, String, Time, TrueClass, and FalseClass.
#
# A factbase may be exported to a file and then imported back:
#
#  fb1 = Factbase.new
#  File.binwrite(file, fb1.export)
#  fb2 = Factbase.new # it's empty
#  fb2.import(File.binread(file))
#
# Here's how to use transactions to ensure data consistency:
#
#  fb = Factbase.new
#  # Successful transaction
#  fb.txn do |fbt|
#    f = fbt.insert
#    f.name = 'John'
#    f.age = 30
#    # If any error occurs here, all changes will be rolled back
#  end
#  # Transaction with rollback
#  fb.txn do |fbt|
#    f = fbt.insert
#    f.name = 'Jane'
#    f.age = 25
#    raise Factbase::Rollback # This will undo all changes in this transaction
#  end
#
# It's impossible to delete properties of a fact. It is however possible to
# delete the entire fact, with the help of the +query()+ and then +delete!()+
# methods.
#
# It's important to use +binwrite+ and +binread+, because the content is
# a chain of bytes, not a text.
#
# It is NOT thread-safe!
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase
  require_relative 'factbase/version'

  # An exception that may be thrown in a transaction, to roll it back.
  class Rollback < StandardError; end

  # Constructor.
  # @param [Array<Hash>] maps Array of facts to start with
  # Symbol property keys are converted to Strings in copies of their maps.
  # Maps with defaults are copied so missing properties stay absent.
  # Ordinary String-keyed maps retain their original identity.
  def initialize(maps = [])
    @maps = normalize(maps)
  end

  # Size, the total number of facts in the factbase.
  # @return [Integer] How many facts are in there
  def size
    @maps.size
  end

  # Iterate over all facts yielding plain hashes.
  # @yieldparam [Hash] fact Each fact as a plain Hash
  # @return [Integer, Enumerator] Total number of facts or Enumerator
  def each(&)
    return to_enum(__method__) unless block_given?
    @maps.each(&)
    @maps.size
  end

  # Insert a new fact and return it.
  #
  # A fact, when inserted, is empty. It doesn't contain any properties.
  #
  # @return [Factbase::Fact] The fact just inserted
  def insert
    map = {}
    @maps << map
    require_relative('factbase/fact') unless defined?(Factbase::Fact)
    Factbase::Fact.new(map)
  end

  # Create a query capable of iterating.
  #
  # There is a Lisp-like syntax, for example:
  #
  #  (eq title 'Object Thinking')
  #  (gt time 2024-03-23T03:21:43Z)
  #  (gt cost 42)
  #  (exists seenBy)
  #  (and
  #    (eq foo 42.998)
  #    (or
  #      (gt bar 200)
  #      (absent zzz)))
  #
  # The full list of terms available in the query you can find in the
  # +README.md+ file of the repository.
  #
  # @param [String|Factbase::Term] term The query to use for selections
  # @param [Array<Hash>|nil] maps The subset of maps (if provided)
  def query(term, maps = nil)
    term = to_term(term) if term.is_a?(String)
    require_relative('factbase/term') unless defined?(Factbase::Term)
    unless term.is_a?(Factbase::Term)
      raise(ArgumentError, "A query must be a String or a Factbase::Term, while #{term.class} provided")
    end
    maps ||= @maps
    require_relative('factbase/query') unless defined?(Factbase::Query)
    Factbase::Query.new(maps, term, self)
  end

  # Convert a query to a term.
  # @param [String] query The query to convert
  # @return [Factbase::Term] The term
  def to_term(query)
    require_relative('factbase/syntax')
    Factbase::Syntax.new(query).to_term
  end

  # Run an ACID transaction, which will either modify the factbase
  # or rollback in case of an error.
  #
  # If necessary to terminate a transaction and rollback all changes,
  # you should raise the +Factbase::Rollback+ exception:
  #
  #  fb = Factbase.new
  #  fb.txn do |fbt|
  #    fbt.insert.bar = 42
  #    raise Factbase::Rollback
  #  end
  #
  # At the end of this script, the factbase will be empty. No facts will be
  # inserted and all changes that happened in the block will be rolled back.
  #
  # @return [Factbase::Churn] How many facts have been changed (zero if rolled back)
  def txn
    require_relative('factbase/lazy_taped')
    taped = Factbase::LazyTaped.new(@maps)
    require_relative('factbase/churn')
    churn = Factbase::Churn.new
    done = false
    catch(:commit) do
      require_relative('factbase/light')
      commit = false
      catch(:rollback) do
        yield(Factbase::Light.new(Factbase.new(taped)))
        commit = true
      end
      done = true
      return churn unless commit
    rescue Factbase::Rollback
      done = true
      return churn
    end
    done = true
    seen = {}.compare_by_identity
    garbage = {}.compare_by_identity
    taped.deleted.each do |oid|
      original = @maps.find { |m| m.object_id == oid }
      next if original.nil?
      garbage[original] = true
      churn.append(0, 1, 0)
    end
    taped.inserted.each do |oid|
      b = taped.find_by_object_id(oid)
      next if b.nil?
      next if seen.key?(b)
      seen[b] = true
      @maps << b
      churn.append(1, 0, 0)
    end
    positions = nil
    taped.added.each do |oid|
      b = taped.find_by_object_id(oid)
      next if b.nil?
      next if seen.key?(b)
      original = taped.source_of(b)
      positions ||=
        begin
          h = {}.compare_by_identity
          @maps.each_with_index { |m, i| h[m] = i }
          h
        end
      pos = original.nil? || garbage.key?(original) ? nil : positions[original]
      if pos.nil?
        garbage[original] = true if original
        @maps << b
      else
        @maps[pos] = b
      end
      churn.append(0, 0, 1)
    end
    @maps.delete_if { |m| garbage.key?(m) } unless garbage.empty?
    churn
  ensure
    taped&.finish!(@maps)
    raise(RuntimeError, 'The txn block was left by break or return, its changes are lost') unless done || $ERROR_INFO
  end

  # Export it into a chain of bytes.
  #
  # Here is how you can export it to a file, for example:
  #
  #  fb = Factbase.new
  #  fb.insert.foo = 42
  #  File.binwrite("foo.fb", fb.export)
  #
  # The data is binary, it's not a text!
  #
  # @return [String] Binary string containing serialized data
  def export
    Marshal.dump(@maps)
  end

  # Import from a chain of bytes.
  #
  # Here is how you can read it from a file, for example:
  #
  #  fb = Factbase.new
  #  fb.import(File.binread("foo.fb"))
  #
  # The facts that existed in the factbase before importing will remain there.
  # The facts from the incoming byte stream will be added to them.
  # All incoming properties are validated before any facts are added.
  #
  # This method supports both the original format (Array of maps) and
  # the IndexedFactbase format (Hash with :maps and :idx keys).
  #
  # SECURITY: the input must come from a source you trust, because it is
  # deserialized with +Marshal.load+. Loading a +Marshal+ stream crafted
  # by an attacker can execute arbitrary code in the calling process,
  # so never call +import+ on bytes received over the network, read from
  # a user-supplied path, or pulled from any other untrusted channel
  # without an out-of-band integrity check. See the official Ruby
  # security notes for +Marshal.load+ at
  # https://docs.ruby-lang.org/en/3.3/security_rdoc.html#label-Marshal.load
  # for details.
  #
  # @param [String] bytes Binary string to import
  # @yieldparam [Integer] count Number of facts appended by this import
  def import(bytes)
    raise(StandardError, 'The input is nil, cannot load a factbase') if bytes.nil?
    raise(StandardError, 'Empty input, cannot load a factbase') if bytes.empty?
    begin
      data = Marshal.load(bytes)
      data = Marshal.load(data[:maps]) if data.is_a?(Hash) && data.key?(:maps)
    rescue TypeError, ArgumentError, RegexpError, RuntimeError, NoMemoryError => e
      raise(StandardError, "The input is not a valid factbase: #{e.message}")
    end
    unless data.is_a?(Array) && data.all?(Hash)
      raise(StandardError, 'The input is not a valid factbase: expected an array of maps')
    end
    @maps.concat(validated(normalize(data))).tap { yield(data.size) if block_given? }
  end

  private

  # Check every property of normalized maps the way a +Fact+ checks a write.
  # For an empty list, a temporary write checks the name without changing the imported map.
  # @param [Array<Hash>] maps Maps with String property names
  # @return [Array<Hash>] The same maps, if all their properties are valid
  def validated(maps)
    require_relative('factbase/fact')
    maps.each do |map|
      fact = Factbase::Fact.new({})
      map.each do |key, values|
        unless key.is_a?(String) && values.is_a?(Array)
          raise(ArgumentError, 'expected string properties with arrays of values')
        end
        fact.method_missing("#{key}=", true) if values.empty?
        values.each { |value| fact.method_missing("#{key}=", value) }
      end
    end
  rescue ArgumentError => e
    raise(StandardError, "The input is not a valid factbase: #{e.message}")
  end

  # Normalize Symbol keys and Hash defaults without changing the caller's maps.
  # @param [Array<Hash>, Object] maps Maps or a transaction collection
  # @return [Array<Hash>, Object] Maps with String property names
  def normalize(maps)
    return maps unless maps.is_a?(Array)
    special =
      lambda do |map|
        map.is_a?(Hash) && (map.keys.any?(Symbol) || !map.default_proc.nil? || !map.default.nil?)
      end
    return maps unless maps.any?(&special)
    maps.map do |map|
      next map unless special.call(map)
      map.each_with_object({}) do |(key, values), normalized|
        name = key.is_a?(Symbol) ? key.to_s : key
        if normalized.key?(name)
          raise(ArgumentError, "The map has a duplicate property #{name.inspect} after normalizing Symbol keys")
        end
        normalized[name] = values
      end
    end
  end
end
