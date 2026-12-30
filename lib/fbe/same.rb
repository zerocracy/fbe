# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'

# Tells whether the fact carries exactly the times the attributes ask for.
#
# The match query renders a +Time+ with a second of precision, because
# +Factbase::Syntax+ cannot parse a fraction, so the candidates it returns
# must be compared to the original values here.
#
# @param [Factbase::Fact] fact The fact found by the query
# @param [Hash] attrs The attributes the caller asked for
# @return [Boolean] TRUE if every Time attribute is in the fact
def Fbe.same?(fact, attrs)
  attrs.all? { |k, v| !v.is_a?(Time) || [fact[k.to_s]].flatten.include?(v) }
end

module Fbe
  # Check all setters on a detached fact before touching the caller's factbase.
  # Both helpers can run inside an existing transaction, which cannot be nested.
  def self.insert(fb, attrs)
    staged = Factbase.new.insert
    attrs.each { |key, value| staged.public_send(:"#{key}=", value) }
    fact = fb.insert
    attrs.each { |key, value| fact.public_send(:"#{key}=", value) }
    fact
  end
  private_class_method :insert
end
