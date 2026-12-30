# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/delete'
require_relative '../../lib/fbe/delete_one'
require_relative '../../lib/fbe/overwrite'
require_relative '../test__helper'

# A fact created outside a job retains its provenance when edited by one.
class TestJobProvenance < Fbe::Test
  def test_scalar_overwrite
    check_job { |fact, fb| Fbe.overwrite(fact, 'score', 3, fb:) }
  end

  def test_hash_overwrite
    check_job { |fact, fb| Fbe.overwrite(fact, { score: 3 }, fb:) }
  end

  def test_deleting_a_property
    check_job { |fact, fb| Fbe.delete(fact, 'score', fb:) }
  end

  def test_deleting_one_value
    check_job { |fact, fb| Fbe.delete_one(fact, 'score', 2, fb:) }
  end

  private

  def check_job
    raw = Factbase.new
    original = Fbe.fb(fb: raw, global: {}, options: Judges::Options.new, loog: Loog::NULL).insert
    original.score = 2
    original.name = 'test'
    assert_nil(original['_job'])
    fb = Fbe.fb(fb: raw, global: {}, options: Judges::Options.new(job_id: 42), loog: Loog::NULL)
    yield(fb.query('(exists name)').each.first, fb)
    after = fb.query('(exists name)').each.first
    refute_equal([2], after['score'])
    assert_equal(original['_id'], after['_id'])
    assert_nil(after['_job'])
    assert_equal([42], fb.insert['_job'])
  end
end
