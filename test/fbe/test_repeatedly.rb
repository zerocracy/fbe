# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/repeatedly'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestRepeatedly < Fbe::Test
  def test_reads_area_with_backslashes
    times = [0, 0.5, 2]
    ['tail\\', 'path\\to\\file', "slash\\'quote", 'slash\\"quote', "line\nbreak\\"].each do |area|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      pmp = fb.insert
      pmp.what = 'pmp'
      pmp.area = area
      pmp.interval = 1
      runs = 0
      now = Time.now
      times.each do |elapsed|
        Time.stub(:now, now + (elapsed * 3600)) do
          Fbe.repeatedly(area, 'interval', fb:, judge: 'test', loog: Loog::NULL) { runs += 1 }
        end
      end
      assert_equal(2, runs, "The configured interval in hours was ignored for #{area.inspect}")
    end
  end

  def test_reuses_marker_with_backslashes
    times = [0, 0.5, 48]
    ['tail\\', 'path\\to\\file', "slash\\'quote", 'slash\\"quote', "line\nbreak\\"].each do |judge|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      runs = 0
      now = Time.now
      times.each do |elapsed|
        Time.stub(:now, now + (elapsed * 3600)) do
          Fbe.repeatedly('quality', 'interval', fb:, judge:, loog: Loog::NULL) { runs += 1 }
        end
      end
      assert_equal(2, runs, "The marker was ignored for #{judge.inspect}")
      assert_equal(1, fb.size)
      assert(fb.query('(always)').each.all? { |f| f.judge == judge })
    end
  end

  def test_simple
    $fb = Factbase.new
    $loog = Loog::NULL
    $options = Judges::Options.new
    judge = 'test'
    $global = {}
    3.times do
      Fbe.repeatedly('pmp', 'every_x_hours', judge:) do |f|
        f.foo = 42
      end
    end
    assert_equal(1, $fb.size)
    assert_equal(42, $fb.query('(always)').each.first.foo)
  end

  def test_log_uses_judge_parameter_not_global
    $judge = 'global_judge'
    fb = Factbase.new
    $fb = fb
    $global = {}
    $options = Judges::Options.new
    loog = Loog::Buffer.new
    $loog = loog
    judge = 'custom_judge'
    Fbe.repeatedly('pmp', 'every_x_hours', fb:, loog:, judge:) do |f|
      f.foo = 42
    end
    Fbe.repeatedly('pmp', 'every_x_hours', fb:, loog:, judge:) do |f|
      f.foo = 42
    end
    output = loog.to_s
    assert_includes(output, 'custom_judge')
    refute_includes(output, 'global_judge')
  end

  def test_failed_block_does_not_lock_out_next_run
    $fb = Factbase.new
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    judge = 'failing-judge'
    assert_raises(RuntimeError) do
      Fbe.repeatedly('pmp', 'every_x_hours', judge:) do |_f|
        raise(RuntimeError, 'oops')
      end
    end
    ran = false
    Fbe.repeatedly('pmp', 'every_x_hours', judge:) do |_f|
      ran = true
    end
    assert(ran)
  end

  def test_refuses_block_that_sets_what
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(Fbe::Error, 'the block replaces what of the marker') do
      Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'judge-one', loog: Loog::NULL) { |f| f.what = 'stats' }
    end
  end

  def test_refuses_block_that_sets_judge
    seed = Random.new_seed
    judge = "судья-#{Random.new(seed).rand(1_000)}"
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(Fbe::Error, "the block replaces judge '#{judge}' of the marker, seed #{seed}") do
      Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'judge-one', loog: Loog::NULL) { |f| f.judge = judge }
    end
  end

  def test_leaves_one_marker_when_block_tries_to_set_what
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    2.times do
      Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'judge-one', loog: Loog::NULL) { |f| f.what = 'stats' }
    rescue Fbe::Error
      nil
    end
    assert_equal(1, fb.size, 'every run leaves one more orphan marker')
  end

  def test_lets_block_read_what_of_marker
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    seen = nil
    Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'judge-one', loog: Loog::NULL) { |f| seen = f.what }
    assert_equal('repeatedly', seen, 'the block cannot read what of the marker')
  end

  def test_requires_block_before_creating_a_fact
    fb = Factbase.new
    assert_raises(Fbe::Error) do
      Fbe.repeatedly('pmp', 'every_x_hours', fb:, loog: Loog::NULL, judge: 'test')
    end
    assert_empty(fb.query('(always)').each.to_a)
  end

  def test_writes_the_marker_into_the_given_factbase
    $fb = Factbase.new
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: $options, loog: Loog::NULL)
    Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'test') do |f|
      f.foo = 42
    end
    Time.stub(:now, Time.now + (25 * 60 * 60)) do
      Fbe.repeatedly('pmp', 'every_x_hours', fb:, judge: 'test') do |f|
        f.bar = 7
      end
    end
    assert_equal(0, $fb.size)
    assert_equal(1, fb.size)
    assert_equal(7, fb.query('(always)').each.first['bar'].first)
  end

  def test_replaces_properties_set_in_previous_run
    opts = Judges::Options.new
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    3.times do |i|
      Time.stub(:now, Time.now + (i * 25 * 60 * 60)) do
        Fbe.repeatedly('monitoring', 'hours_between_checks', fb:, judge: 'test', loog: Loog::NULL) do |f|
          f.servers_checked = i + 1
        end
      end
    end
    assert_equal(1, fb.size)
    assert_equal([3], fb.query('(always)').each.first['servers_checked'])
  end

  def test_does_not_adopt_a_conclusion_fact_as_its_marker
    fb = Factbase.new
    judge = 'my-judge'
    fb.txn do |fbt|
      f = fbt.insert
      f.what = judge
      f.details = 'Something long enough to satisfy the rules of the game'
      f.when = Time.now
    end
    Fbe.repeatedly('pmp', 'every_x_hours', fb:, loog: Loog::NULL, judge:) do |f|
      f.total = 42
    end
    conclusion = fb.query("(eq what '#{judge}')").each.first
    assert_nil(conclusion['total'], 'the conclusion fact must not be touched by the marker')
    marker = fb.query("(and (eq what 'repeatedly') (eq judge '#{judge}'))").each.first
    refute_nil(marker, 'a dedicated marker fact must exist')
  end

  def test_area_with_single_quote
    fb = Factbase.new
    $fb = fb
    $loog = Loog::NULL
    $options = Judges::Options.new
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = "te'st"
      f.every_x_hours = 24
    end
    $global = {}
    Fbe.repeatedly("te'st", 'every_x_hours', fb:, judge: 'test') do |f|
      f.foo = 42
    end
    assert_equal(2, fb.size)
  end

  def test_judge_with_single_quote
    fb = Factbase.new
    $fb = fb
    $loog = Loog::NULL
    $options = Judges::Options.new
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = 'quality'
      f.every_x_hours = 24
    end
    $global = {}
    Fbe.repeatedly('quality', 'every_x_hours', fb:, judge: "te'st") do |f|
      f.foo = 42
    end
    assert_equal(2, fb.size)
  end

  def test_uses_daily_default_when_the_area_fact_omits_the_interval
    seed = Random.new_seed
    area = "качество-#{Random.new(seed).rand(1_000)}"
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = area
      f.days = 5
    end
    Fbe.repeatedly(area, 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |f|
      f.foo = 42
    end
    ran = false
    Time.stub(:now, Time.now + (23 * 60 * 60)) do
      Fbe.repeatedly(area, 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |_f|
        ran = true
      end
    end
    refute(ran, "the judge ran again 23 hours later, while the area '#{area}' has no interval, seed is #{seed}")
  end

  def test_runs_again_after_a_day_when_the_area_fact_omits_the_interval
    seed = Random.new_seed
    area = "качество-#{Random.new(seed).rand(1_000)}"
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = area
      f.days = 5
    end
    Fbe.repeatedly(area, 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |f|
      f.foo = 42
    end
    ran = false
    Time.stub(:now, Time.now + (25 * 60 * 60)) do
      Fbe.repeatedly(area, 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |_f|
        ran = true
      end
    end
    assert(ran, "the judge stayed idle 25 hours later, while the area '#{area}' has no interval, seed is #{seed}")
  end

  def test_prefers_the_configured_interval_over_the_daily_default
    seed = Random.new_seed
    hours = Random.new(seed).rand(2..6)
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = 'качество'
      f.every_x_hours = hours
    end
    Fbe.repeatedly('качество', 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |f|
      f.foo = 42
    end
    ran = false
    Time.stub(:now, Time.now + ((hours + 1) * 60 * 60)) do
      Fbe.repeatedly('качество', 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |_f|
        ran = true
      end
    end
    assert(ran, "the judge stayed idle #{hours + 1} hours later, while the interval is #{hours}, seed is #{seed}")
  end

  def test_waits_for_the_configured_interval
    seed = Random.new_seed
    hours = Random.new(seed).rand(2..6)
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = 'quality'
      f.every_x_hours = hours
    end
    Fbe.repeatedly('quality', 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |f|
      f.foo = 42
    end
    ran = false
    Time.stub(:now, Time.now + ((hours - 1) * 60 * 60)) do
      Fbe.repeatedly('quality', 'every_x_hours', fb:, judge: 'test', loog: Loog::NULL) do |_f|
        ran = true
      end
    end
    refute(ran, "the judge ran #{hours - 1} hours later, while the interval is #{hours}, seed is #{seed}")
  end
end
