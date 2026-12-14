# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/consider'
require_relative '../test__helper'

# Missing callbacks must be diagnosed independently of the data.
class TestConclusionBlocks < Fbe::Test
  def test_conclude_requires_its_configuration_block
    error = assert_raises(Fbe::Error) { Fbe.conclude(fb: Factbase.new, **settings) }
    assert_equal('A block is required by conclude', error.message)
  end

  def test_draw_reports_a_missing_block_before_inserting
    fb = Factbase.new
    fb.insert.foo = 1
    error =
      assert_raises(Fbe::Error) do
        Fbe.conclude(fb:, **settings) do
          quota_unaware
          on('(exists foo)')
          draw
        end
      end
    assert_equal('A block is required by draw', error.message)
    assert_equal(1, fb.size)
  end

  def test_consider_reports_a_missing_block_even_when_no_fact_matches
    fb = Factbase.new
    error = assert_raises(Fbe::Error) { Fbe.consider('(always)', fb:, quota_aware: false, **settings) }
    assert_equal('A block is required by consider', error.message)
    assert_equal(0, Fbe.consider('(always)', fb:, quota_aware: false, **settings) { flunk })
  end

  private

  def settings
    { judge: 'test', loog: Loog::NULL, options: Judges::Options.new, global: {} }
  end
end
