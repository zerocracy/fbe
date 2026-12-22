# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require_relative '../fbe'
require_relative 'fb'

# Delete a few facts, knowing their IDs.
#
# @param [Array] facts List of facts to kill
# @param [Factbase] fb The factbase to use (defaults to Fbe.fb)
# @raise [Fbe::Error] If facts is nil
def Fbe.kill_if(facts, fb: Fbe.fb, fid: '_id')
  raise(Fbe::Error, 'The facts are nil') if facts.nil?
  ids = []
  facts.each do |f|
    if block_given?
      t = yield(f)
      next unless t
    end
    found = f[fid]
    raise(Fbe::Error, "The fact has no #{fid.inspect} property: #{f}") if found.nil? || found.empty?
    ids << found.first
  end
  ids.uniq!
  return 0 if ids.empty?
  ids.each_slice(50).sum do |slice|
    terms = slice.map { |id| Factbase::Term.new(:eq, [fid.to_sym, id]) }
    fb.query(terms.one? ? terms.first : Factbase::Term.new(:or, terms)).delete!
  end
end
