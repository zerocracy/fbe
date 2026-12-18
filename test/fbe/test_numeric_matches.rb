# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fbe/if_absent'
require_relative '../../lib/fbe/just_one'
require_relative '../test__helper'

# Factbase numeric equality can match two different stored types.
class TestNumericMatches < Fbe::Test
  def test_just_one_finds_the_requested_type
    fb = Factbase.new
    fb.insert.amount = 1
    2.times do
      match = Fbe.just_one(fb:) { |f| f.amount = 1.0 }
      assert_instance_of(Float, match.amount)
    end
    assert_equal(2, fb.size)
  end

  def test_if_absent_inserts_an_integer_after_a_float
    fb = Factbase.new
    fb.insert.amount = 1.0
    added = Fbe.if_absent(fb:) { |f| f.amount = 1 }
    refute_nil(added)
    assert_instance_of(Integer, added.amount)
    assert_nil(Fbe.if_absent(fb:) { |f| f.amount = 1 })
    assert_equal(2, fb.size)
  end

  def test_later_values_with_the_requested_type_also_match
    fb = Factbase.new
    fact = fb.insert
    fact.amount = 1
    fact.amount = 1.0
    assert_nil(Fbe.if_absent(fb:) { |f| f.amount = 1.0 })
    assert_equal(1, fb.size)
  end
end
