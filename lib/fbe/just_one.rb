# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'
require_relative 'if_absent'

# Ensures exactly one fact exists with the specified attributes in the factbase.
#
# This method creates a new fact if none exists with the given attributes,
# or returns an existing fact if one already matches. Useful for preventing
# duplicate facts while ensuring required facts exist.
#
# @example Creating or finding a unique fact
#   require 'fbe/just_one'
#   fact = Fbe.just_one do |f|
#     f.what = 'github_issue'
#     f.issue_id = 123
#     f.repository = 'zerocracy/fbe'
#   end
#   # Returns existing fact if one exists with these exact attributes,
#   # otherwise creates and returns a new fact
#
# @example Attributes are matched exactly (case-sensitive)
#   Fbe.just_one { |f| f.name = 'Test' }  # Creates fact with name='Test'
#   Fbe.just_one { |f| f.name = 'test' }  # Creates another fact (different case)
#
# @param [Factbase] fb The factbase to search/insert into (defaults to Fbe.fb)
# @yield [Factbase::Fact] Block to set attributes on the fact
# @return [Factbase::Fact] The existing or newly created fact
# @raise [Fbe::Error] When no block is given
# @note System attributes (_id, _time, _version) are ignored when matching
def Fbe.just_one(fb: Fbe.fb, &)
  raise(Fbe::Error, 'A block is required by just_one') unless block_given?
  Fbe.if_absent(fb:, always: true, &)
end
