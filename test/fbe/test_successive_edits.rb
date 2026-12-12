# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fbe/delete'
require_relative '../../lib/fbe/delete_one'
require_relative '../../lib/fbe/overwrite'
require_relative '../test__helper'

class TestSuccessiveEdits < Fbe::Test
  def test_recreates_a_fact_with_a_scalar_timestamp_and_repeated_observations
    fb = Factbase.new
    fact = fb.insert
    fact._id = 19
    fact.status = 'draft'
    Fbe.overwrite(fact, 'status', 'ready', fb:)
    stamp = Time.new(2025, 1, 1, 12, 0, 0, '-05:00').freeze
    Fbe.overwrite(fact, { status: 'done', when: stamp, observations: [1, 3, 3] }, fb:)
    stored = fb.query('(eq _id 19)').each.first
    assert_equal([[stamp], [1, 3, 3], ['done']], %w[when observations status].map { |key| stored[key] })
    later = Time.new(2025, 1, 2, 12, 0, 0, '-05:00').freeze
    Fbe.overwrite(fact, 'when', later, fb:)
    assert_equal([Time.utc(2025, 1, 2, 17)], fb.query('(eq _id 19)').each.first['when'])
    assert_equal([-18_000, -18_000], [stamp.utc_offset, later.utc_offset])
  end

  def test_no_op_deletions_in_a_caller_transaction
    fb = Factbase.new
    fact = fb.insert
    fact.serial = 19
    fact.status = 'draft'
    fact.temporary = 'remove'
    Fbe.delete(fact, 'temporary', fb:, id: 'serial')
    Fbe.overwrite(fact, 'status', 'ready', fb:, fid: 'serial')
    fb.txn do |transaction|
      assert_nil(Fbe.delete(fact, 'temporary', fb: transaction, id: 'serial'))
      assert_nil(Fbe.delete_one(fact, 'status', 'draft', fb: transaction, id: 'serial'))
    end
    assert_equal(['ready'], fb.query('(eq serial 19)').each.first['status'])
  end

  def test_keeps_previous_edits_when_reusing_a_reference
    fb = Factbase.new
    fact = fb.insert
    fact.serial = 19
    fact.status = 'draft'
    fact.priority = 1
    fact.priority = 2
    fact.temporary = 'remove'
    Fbe.overwrite(fact, 'status', 'ready', fb:, fid: 'serial')
    Fbe.overwrite(fact, { batch: 17 }, fb:, fid: 'serial')
    lookup = -> { fb.query('(eq serial 19)').each.first }
    assert_equal([17], lookup.call['batch'])
    Fbe.delete_one(fact, 'priority', 1, fb:, id: 'serial')
    assert_equal(['ready'], lookup.call['status'])
    Fbe.delete(fact, 'temporary', fb:, id: 'serial')
    assert_equal([2], lookup.call['priority'])
    Fbe.overwrite(fact, { status: 'reviewed' }, fb:, fid: 'serial')
    result = lookup.call
    assert_equal(['reviewed'], result['status'])
    assert_equal([17], result['batch'])
    assert_equal([2], result['priority'])
    assert_nil(result['temporary'])
    assert_equal(1, fb.size)
  end
end
