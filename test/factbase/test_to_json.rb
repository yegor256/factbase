# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../test__helper'
require 'loog'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/to_json'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestToJSON < Factbase::Test
  def test_round_trips_picosecond_timestamps
    fb = Factbase.new
    times = %w[2024-02-29T12:00:00.123456789001Z 2024-02-29T12:00:00.123456789002Z]
    f = fb.insert
    times.each { |stamp| f.at = Time.iso8601(stamp) }
    f.at = Time.utc(2024, 2, 29, 12) + Rational(1, 3)
    actual = JSON.parse(Factbase::ToJSON.new(fb).json).first.fetch('at')
    assert_equal(times, actual.first(2))
    assert_equal('2024-02-29T12:00:00.333333333Z', actual.last)
  end

  def test_simple_rendering
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.foo = 256
    assert_equal(256, JSON.parse(Factbase::ToJSON.new(fb).json)[0]['foo'][1])
  end

  def test_converts_every_time_in_a_list
    start = Time.new(2025, 1, 1, 1, 0, 0, '+03:00')
    finish = Time.new(2025, 1, 1, 23, 0, 0, '-02:00') + Rational(1, 1_000_000_000)
    values = ['open', start, 7, false, finish, 'closed']
    fb = Factbase.new([{ '_id' => [7], 'history' => values.dup }])
    row = JSON.parse(Factbase::ToJSON.new(fb).json).first
    assert_equal(7, row.fetch('_id'))
    assert_equal(
      [
        'open',
        '2024-12-31T22:00:00.000000000Z',
        7,
        false,
        '2025-01-02T01:00:00.000000001Z',
        'closed'
      ],
      row.fetch('history')
    )
    assert_equal(values, fb.query('(eq _id 7)').each.first['history'])
    assert_equal(10_800, start.utc_offset)
    assert_equal(-7200, finish.utc_offset)
  end

  def test_identifies_a_bad_trailing_element
    fb = Factbase.new
    fact = fb.insert
    fact._id = 49
    fact.history = 'open'
    fact.history = "closed\xFF".b
    error = assert_raises(ArgumentError) { Factbase::ToJSON.new(fb).json }
    assert_includes(error.message, '#49')
    assert_includes(error.message, "'history'")
  end

  def test_sort_keys
    fb = Factbase.new
    f = fb.insert
    f.c = 42
    f.b = 1
    f.a = 256
    json = Factbase::ToJSON.new(fb).json
    assert_includes(json, '{"a":256,"b":1,"c":42}', json)
  end

  def test_empty_factbase
    assert_equal('[]', Factbase::ToJSON.new(Factbase.new).json)
  end

  def test_time_value
    fb = Factbase.new
    fb.insert.when = Time.now
    json = JSON.parse(Factbase::ToJSON.new(fb).json)
    assert_kind_of(String, json[0]['when'])
    refute_empty(json[0]['when'])
  end

  def test_time_value_in_iso8601
    fb = Factbase.new
    fb.insert.when = Time.utc(2026, 9, 1, 10, 20, 30, 123_456)
    assert_equal('2026-09-01T10:20:30.123456000Z', JSON.parse(Factbase::ToJSON.new(fb).json)[0]['when'])
  end

  def test_keeps_nanoseconds_of_time
    fb = Factbase.new
    fb.insert.when = Time.utc(2026, 9, 30) + Rational(123_456_789, 1_000_000_000)
    assert_equal('2026-09-30T00:00:00.123456789Z', JSON.parse(Factbase::ToJSON.new(fb).json)[0]['when'])
  end

  def test_keeps_offset_of_stored_time
    time = Time.new(2024, 1, 1, 12, 0, 0, '+03:00')
    json = Factbase::ToJSON.new(Factbase.new([{ '_id' => [1], 'when' => [time] }])).json
    assert_equal('2024-01-01T09:00:00.000000000Z', JSON.parse(json)[0]['when'], json)
    assert_equal(10_800, time.utc_offset, 'printing moved the stored time to UTC')
  end

  def test_string_value
    fb = Factbase.new
    fb.insert.text = 'hello'
    assert_equal('hello', JSON.parse(Factbase::ToJSON.new(fb).json)[0]['text'])
  end

  def test_names_the_property_that_is_not_valid_utf8
    fb = Factbase.new
    bad = +"bad\xFF"
    bad.force_encoding('UTF-8')
    fb.insert.text = bad
    e = assert_raises(StandardError) { Factbase::ToJSON.new(fb).json }
    assert_includes(e.message, "'text'", e.message)
  end

  def test_prints_binary_strings_containing_utf8_text
    fb = Factbase.new
    row = fb.insert
    row.name = 'café'.b
    row.name = '東京'.b
    assert_equal(%w[café 東京], JSON.parse(Factbase::ToJSON.new(fb).json).first.fetch('name'))
    assert_equal([Encoding::BINARY, Encoding::BINARY], row['name'].map(&:encoding))
  end

  def test_names_the_property_with_raw_bytes
    fb = Factbase.new
    fb.insert.text = "\xFF\xFE".b
    e = assert_raises(ArgumentError) { Factbase::ToJSON.new(fb).json }
    assert_includes(e.message, "'text'", e.message)
  end

  def test_sorts_by_the_symbol_used_in_input_maps
    fb = Factbase.new([{ rank: [8] }, { rank: [2] }])
    rendered = Factbase::ToJSON.new(fb, :rank).json
    assert_equal([2, 8], JSON.parse(rendered).map { |row| row.fetch('rank') })
    assert_equal(Factbase::ToJSON.new(fb, 'rank').json, rendered)
  end

  def test_custom_sort_key
    fb = Factbase.new
    fb.insert.prio = 2
    fb.insert.prio = 1
    fb.insert.prio = 3
    json = JSON.parse(Factbase::ToJSON.new(fb, 'prio').json)
    assert_equal(1, json[0]['prio'])
    assert_equal(2, json[1]['prio'])
    assert_equal(3, json[2]['prio'])
  end

  def test_prints_facts_modified_inside_txn
    seed = Random.new_seed
    fb = Factbase.new
    fb.insert._id = 1
    value = Random.new(seed).rand(1..1000)
    text = nil
    fb.txn do |fbt|
      fbt.query('(eq _id 1)').each { |f| f.bar = value }
      text = Factbase::ToJSON.new(fbt).json
    end
    assert_includes(text, "\"bar\":#{value}", "printed facts miss the bar of #{value} written inside txn, seed #{seed}")
  end
end
