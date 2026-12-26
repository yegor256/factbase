# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Yegor Bugayenko
# SPDX-License-Identifier: MIT

require_relative '../taped'

# Read map identities when combining predicted sets, without requesting writable maps.
module Factbase::Candidates
  private

  def candidates(maps)
    return maps.to_a unless maps.is_a?(Factbase::Taped)
    maps.each.map(&:_source)
  end
end
