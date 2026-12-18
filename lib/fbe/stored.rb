# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require_relative '../fbe'

module Fbe
  # Find the stored version of a fact that an earlier edit may have recreated.
  #
  # @param [Factbase::Fact] fact The caller's reference
  # @param [String] key The fact identifier property
  # @param [Factbase] fb The factbase being edited
  # @return [Factbase::Fact] The stored fact, or the original reference if there is no unique match
  def self.stored(fact, key, fb)
    id = fact[key]&.first
    return fact if id.nil?
    matches = fb.query(Factbase::Term.new(:eq, [key.to_sym, id])).each.take(2)
    matches.one? ? matches.first : fact
  end
  private_class_method :stored
end
