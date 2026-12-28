# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require 'timeout'
require_relative '../../lib/fbe/regularly'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestRegularly < Fbe::Test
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
        Time.stub(:now, now + (elapsed * 86_400)) do
          Fbe.regularly(area, 'interval', fb:, judge: 'test', loog: Loog::NULL) { runs += 1 }
        end
      end
      assert_equal(2, runs, "The configured interval in days was ignored for #{area.inspect}")
    end
  end

  def test_reuses_marker_with_backslashes
    times = [0, 0.5, 16]
    ['tail\\', 'path\\to\\file', "slash\\'quote", 'slash\\"quote', "line\nbreak\\"].each do |judge|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      runs = 0
      now = Time.now
      times.each do |elapsed|
        Time.stub(:now, now + (elapsed * 86_400)) do
          Fbe.regularly('quality', 'interval', fb:, judge:, loog: Loog::NULL) { runs += 1 }
        end
      end
      assert_equal(2, runs, "The marker was ignored for #{judge.inspect}")
      assert_equal(2, fb.size)
      assert(fb.query('(always)').each.all? { |f| f.judge == judge })
    end
  end

  def test_simple
    fb = Factbase.new
    loog = Loog::NULL
    judge = 'test'
    2.times do
      Fbe.regularly('pmp', 'interval', 'days', fb:, loog:, judge:) do |f|
        f.foo = 42
      end
    end
    assert_equal(1, fb.size)
  end

  def test_concurrent_calls_run_only_once
    fb = Factbase::SyncFactbase.new(Factbase.new)
    entered = Queue.new
    gate = Queue.new
    runs = Queue.new
    txn = fb.method(:txn)
    synchronized =
      lambda do |&block|
        entered << true
        gate.pop
        txn.call(&block)
      end
    fb.stub(:txn, synchronized) do
      threads =
        Array.new(2) do
          Thread.new do
            Fbe.regularly('pmp', 'interval', fb:, loog: Loog::NULL, judge: 'test') { runs << true }
          end
        end
      begin
        Timeout.timeout(5) do
          2.times { entered.pop }
          2.times { gate << true }
          threads.each(&:value)
        end
      ensure
        threads.each(&:kill)
        threads.each(&:join)
      end
    end
    assert_equal(1, runs.size, 'Concurrent calls must execute the judge only once')
    assert_equal(1, fb.query("(eq what 'regularly')").each.count)
  end

  def test_waits_for_a_fractional_interval
    assert_equal(0, regular_runs(0.5, 3600), 'One hour must be too early for an interval of half a day')
  end

  def test_runs_after_a_fractional_interval
    assert_equal(1, regular_runs(0.5, 13 * 3600), 'Thirteen hours must be enough for an interval of half a day')
  end

  def test_rolls_back
    fb = Factbase.new
    loog = Loog::NULL
    judge = 'test'
    Fbe.regularly('pmp', 'interval', 'days', fb:, loog:, judge:) do |_f|
      raise(Factbase::Rollback)
    end
    assert_equal(0, fb.size)
  end

  def test_log_uses_judge_parameter_not_global
    $judge = 'global_judge'
    fb = Factbase.new
    loog = Loog::Buffer.new
    judge = 'custom_judge'
    Fbe.regularly('pmp', 'interval', 'days', fb:, loog:, judge:) do |f|
      f.foo = 42
    end
    Fbe.regularly('pmp', 'interval', 'days', fb:, loog:, judge:) do |f|
      f.foo = 42
    end
    output = loog.to_s
    assert_includes(output, 'custom_judge')
    refute_includes(output, 'global_judge')
  end

  def test_uses_default_since_days_when_pmp_lacks_property
    fb = Factbase.new
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = 'quality'
      f.interval = 3
    end
    loog = Loog::NULL
    judge = 'test'
    Fbe.regularly('quality', 'interval', 'days', fb:, loog:, judge:) do |f|
      f.foo = 42
    end
    assert_equal(2, fb.size)
    fact = fb.query("(and (eq what 'regularly') (eq judge '#{judge}'))").each.first
    refute_nil(fact)
    assert_in_delta(28 * 24 * 60 * 60, fact.when - fact.since, 2)
  end

  def test_waits_for_the_interval_before_running_again
    [[3, 2, 4], [nil, 6, 8]].each do |every, early, late|
      fb = Factbase.new
      fb.txn do |fbt|
        f = fbt.insert
        f.what = 'pmp'
        f.area = 'quality'
        f.interval = every unless every.nil?
      end
      start = Time.now
      runs = 0
      { 0 => 1, early => 1, late => 2 }.each do |days, expected|
        Time.stub(:now, start + (days * 24 * 60 * 60)) do
          Fbe.regularly('quality', 'interval', fb:, loog: Loog::NULL, judge: 'test') { |_| runs += 1 }
        end
        assert_equal(expected, runs, "after #{days} days with the interval #{every.inspect}")
      end
    end
  end

  def test_does_not_mistake_a_conclusion_fact_for_its_own_marker
    fb = Factbase.new
    judge = 'my-judge'
    fb.txn do |fbt|
      f = fbt.insert
      f.what = judge
      f.details = 'Something long enough to satisfy the rules of the game'
      f.when = Time.now
    end
    ran = false
    Fbe.regularly('pmp', 'interval', 'days', fb:, loog: Loog::NULL, judge:) do |f|
      ran = true
      f.foo = 42
    end
    assert(ran, 'Fbe.regularly should have run: a conclusion fact is not its own marker')
  end

  def test_area_with_single_quote
    fb = Factbase.new
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = "te'st"
      f.interval = 3
    end
    loog = Loog::NULL
    Fbe.regularly("te'st", 'interval', 'days', fb:, loog:, judge: 'test') do |f|
      f.foo = 42
    end
    assert_equal(2, fb.size)
  end

  def test_reports_latest_collection_after_lengthening_interval
    fb = Factbase.new
    loog = Loog::Buffer.new
    now = Time.now
    [6 * 86_400, 3600].each do |age|
      entry = fb.insert
      entry.what = 'regularly'
      entry.judge = 'stats'
      entry.when = now - age
    end
    Time.stub(:now, now) do
      Fbe.regularly('quality', 'interval', fb:, judge: 'stats', loog:) { flunk('Already collected') }
    end
    assert_includes(loog.to_s, 'stats statistics were collected 1h ago')
    assert_equal(2, fb.size)
  end

  def test_judge_with_single_quote
    fb = Factbase.new
    fb.txn do |fbt|
      f = fbt.insert
      f.what = 'pmp'
      f.area = 'quality'
      f.interval = 3
    end
    loog = Loog::NULL
    Fbe.regularly('quality', 'interval', 'days', fb:, loog:, judge: "te'st") do |f|
      f.foo = 42
    end
    assert_equal(2, fb.size)
  end

  private

  def regular_runs(every, age)
    fb = Factbase.new
    pm = fb.insert
    pm.what = 'pmp'
    pm.area = 'a'
    pm.every = every
    m = fb.insert
    m.what = 'regularly'
    m.judge = 'jj'
    m.when = Time.now - age
    runs = 0
    Fbe.regularly('a', 'every', fb:, judge: 'jj', loog: Loog::NULL) { runs += 1 }
    runs
  end
end
