# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'
require_relative 'fb'

# Delete a few facts, knowing their IDs.
#
# @param [Array] facts List of facts to kill
# @param [Factbase] fb The factbase to use (defaults to Fbe.fb)
# @raise [Fbe::Error] If facts is nil or a selected identifier belongs to multiple facts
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
  return 0 if ids.empty?
  queries =
    ids.each_slice(50).map do |slice|
      query = fb.query("(or #{slice.map { |id| "(eq #{fid} #{id})" }.join(' ')})")
      matches = query.each.map { |fact| fact[fid] }
      duplicate = slice.find { |id| matches.count { |keys| keys.include?(id) } > 1 }
      raise(Fbe::Error, "Multiple facts share #{fid} = #{duplicate}") if duplicate
      query
    end
  queries.sum(&:delete!)
end
