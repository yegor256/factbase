# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require 'yaml'
require_relative '../factbase'
require_relative '../factbase/flatten'

# Factbase to YAML converter.
#
# This class helps converting an entire Factbase to YAML format, for example:
#
#  require 'factbase/to_yaml'
#  fb = Factbase.new
#  puts Factbase::ToYAML.new(fb).yaml
#
# Time properties are emitted as native YAML timestamps. To read this output
# with Psych's safe loader, explicitly permit Time:
#
#  facts = YAML.safe_load(Factbase::ToYAML.new(fb).yaml, permitted_classes: [Time])
#
# Without this option, a timestamp raises Psych::DisallowedClass. This reads
# the rendered data; use Factbase#export and Factbase#import for persistence.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Yegor Bugayenko
# License:: MIT
class Factbase::ToYAML
  # Constructor.
  def initialize(fb, sorter = '_id')
    @fb = fb
    @sorter = sorter
  end

  # Convert the entire factbase into YAML.
  # @return [String] The factbase in YAML format
  def yaml
    YAML.dump(
      Factbase::Flatten.new(@fb.each.to_a, @sorter).it.map do |m|
        m.transform_values { |vv| vv.is_a?(Array) ? vv.map { |v| unicode(v) } : unicode(vv) }
      end
    )
  end

  private

  # Convert text to UTF-8 before passing it to YAML. Keep the original bytes
  # as binary when the string is malformed or has no Unicode mapping.
  # @param [Object] val The value
  # @return [Object] The value, with such a string in UTF-8 or binary
  def unicode(val)
    return val unless val.is_a?(String)
    return val.b unless val.valid_encoding?
    return val if [Encoding::UTF_8, Encoding::BINARY].include?(val.encoding)
    val.encode(Encoding::UTF_8)
  rescue EncodingError
    val.b
  end
end
