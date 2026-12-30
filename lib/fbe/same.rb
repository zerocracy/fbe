# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'

# Checks the times and numeric types of a candidate fact.
#
# The match query renders a +Time+ with a second of precision, because
# +Factbase::Syntax+ cannot parse a fraction, so the candidates it returns
# must be compared to the original values here. An equality query also
# matches an Integer with an equal Float, but a type rule can tell them apart.
#
# @param [Factbase::Fact] fact The fact found by the query
# @param [Hash] attrs The attributes the caller asked for
# @return [Boolean] TRUE if timestamps and numeric values match exactly
def Fbe.same?(fact, attrs)
  system = %w[_id _time _version]
  attrs.all? do |k, v|
    case v
    when Time
      [fact[k.to_s]].flatten.include?(v)
    when Integer, Float
      next true if system.include?(k.to_s)
      Array(fact[k.to_s]).any? { |stored| stored.eql?(v) }
    else
      true
    end
  end
end
