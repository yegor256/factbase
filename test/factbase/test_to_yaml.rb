# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../test__helper'
require 'loog'
require_relative '../../lib/factbase'
require_relative '../../lib/factbase/to_yaml'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class TestToYAML < Factbase::Test
  def test_simple_rendering
    fb = Factbase.new
    f = fb.insert
    f._id = 1
    f.foo = 42
    f.foo = 256
    fb.insert._id = 2
    yaml = YAML.load(Factbase::ToYAML.new(fb).yaml)
    assert_equal(2, yaml.size)
    assert_equal(42, yaml[0]['foo'][0])
    assert_equal(256, yaml[0]['foo'][1])
  end

  def test_sorts_keys
    fb = Factbase.new
    f = fb.insert
    f.b = 42
    f.a = 256
    f.c = 10
    yaml = Factbase::ToYAML.new(fb).yaml
    assert_includes(yaml, "a: 256\n  b: 42\n  c: 10", yaml)
  end

  def test_empty_factbase
    assert_equal("--- []\n", Factbase::ToYAML.new(Factbase.new).yaml)
  end

  def test_time_value
    fb = Factbase.new
    fb.insert.ts = Time.now
    assert_kind_of(Time, YAML.safe_load(Factbase::ToYAML.new(fb).yaml, permitted_classes: [Time, Symbol])[0]['ts'])
  end

  def test_string_value
    fb = Factbase.new
    fb.insert.note = 'hello'
    assert_equal('hello', YAML.load(Factbase::ToYAML.new(fb).yaml)[0]['note'])
  end

  def test_prints_utf16_string
    fb = Factbase.new
    fb.insert.name = 'café'.encode('UTF-16LE')
    assert_equal('café', YAML.load(Factbase::ToYAML.new(fb).yaml)[0]['name'])
  end

  def test_prints_utf32_string_among_other_values
    fb = Factbase.new
    f = fb.insert
    f.name = 'naïve'.encode('UTF-32BE')
    f.name = 'plain'
    f.name = 7
    assert_equal(['naïve', 'plain', 7], YAML.load(Factbase::ToYAML.new(fb).yaml)[0]['name'])
  end

  def test_custom_sorter
    fb = Factbase.new
    f = fb.insert
    f.name = 'b'
    f.w = 2
    f = fb.insert
    f.name = 'a'
    f.w = 1
    out = Factbase::ToYAML.new(fb, 'w').yaml
    assert_equal(%w[a b], YAML.load(out).map { |m| m['name'] }, out)
  end

  def test_preserves_bytes_with_no_unicode_mapping_beside_decodable_text
    fb = Factbase.new
    row = fb.insert
    raw = (+"ID\x81").force_encoding('Windows-1252')
    row.name = raw
    row.name = 'café'.encode('Windows-1252')
    yaml = Factbase::ToYAML.new(fb).yaml
    assert_includes(yaml, '!binary')
    assert_equal([raw.b, 'café'], YAML.safe_load(yaml).first.fetch('name'))
    assert_equal(Encoding::Windows_1252, row['name'].first.encoding)
  end

  def test_prints_invalid_utf8_string_as_binary
    fb = Factbase.new
    bad = +"bad\xFF"
    bad.force_encoding('UTF-8')
    fb.insert.name = bad
    yaml = Factbase::ToYAML.new(fb).yaml
    assert_includes(yaml, '!binary', yaml)
    assert_equal(bad.b, YAML.load(yaml)[0]['name'])
  end

  def test_prints_broken_utf16_string_as_binary
    fb = Factbase.new
    bad = (+"\x00\xD8").force_encoding(Encoding::UTF_16LE)
    fb.insert.name = bad
    yaml = Factbase::ToYAML.new(fb).yaml
    assert_includes(yaml, '!binary', yaml)
    assert_equal(bad.b, YAML.load(yaml)[0]['name'])
  end

  def test_prints_binary_string_as_binary
    fb = Factbase.new
    fb.insert.name = "bad\xFF".b
    yaml = Factbase::ToYAML.new(fb).yaml
    assert_includes(yaml, '!binary', yaml)
    assert_equal("bad\xFF".b, YAML.load(yaml)[0]['name'])
  end

  def test_prints_facts_modified_inside_txn
    seed = Random.new_seed
    fb = Factbase.new
    fb.insert._id = 1
    value = Random.new(seed).rand(1..1000)
    text = nil
    fb.txn do |fbt|
      fbt.query('(eq _id 1)').each { |f| f.bar = value }
      text = Factbase::ToYAML.new(fbt).yaml
    end
    assert_includes(text, "bar: #{value}", "printed facts miss the bar of #{value} written inside txn, seed #{seed}")
  end
end
