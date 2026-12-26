# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../../../lib/factbase/term'
require_relative '../../../lib/factbase/terms/concat'

require_relative '../../test__helper'

class TestConcat < Factbase::Test
  def test_concatenates_parameters_with_different_source_encodings
    fb = Factbase.new
    pieces = ['café'.encode('UTF-16LE'), ' à '.encode('ISO-8859-1'), 'Zürich'.b]
    assert_equal('Réf: café à Zürich', fb.query('(concat "Réf: " $parts missing)').one(fb, parts: pieces))
    assert_equal([Encoding::UTF_16LE, Encoding::ISO_8859_1, Encoding::BINARY], pieces.map(&:encoding))
    assert_equal("\xFF".b, fb.query('(concat $raw)').one(fb, raw: "\xFF".b))
  end

  def test_concat
    assert(
      Factbase::Concat.new([42, 'hi', 3.14, :hey, Time.now]).evaluate(
        fact, [],
        Factbase.new
      ).start_with?('42hi3.14')
    )
  end

  def test_concat_empty
    assert_equal('', Factbase::Concat.new([]).evaluate(fact, [], Factbase.new))
  end

  def test_concat_all_values_of_a_property
    fb = Factbase.new
    f = fb.insert
    f.foo = 'a'
    f.foo = 'b'
    assert_equal('ab', fb.query('(as z (concat foo))').each.to_a.first['z'].first)
  end
end
