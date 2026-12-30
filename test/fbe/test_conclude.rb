# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/syntax'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/conclude'
require_relative '../../lib/fbe/fb'
require_relative '../../lib/fbe/overwrite'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestConclude < Fbe::Test
  def setup
    super
    @globals = [$fb, $epoch, $global, $options, $loog, $judge]
  end

  def teardown
    $fb, $epoch, $global, $options, $loog, $judge = @globals
    super
  end

  def test_restores_globals_after_concluding
    %w[test_ignores_globals test_with_defaults].each do |name|
      before = [Factbase.new, Time.now, {}, Judges::Options.new, Loog::NULL, 'previous-judge']
      $fb, $epoch, $global, $options, $loog, $judge = before
      result = self.class.new(name).run
      assert_predicate(result, :passed?, name)
      after = [$fb, $epoch, $global, $options, $loog, $judge]
      before.zip(after).each do |expected, actual|
        assert_same(expected, actual, name)
      end
    end
  end

  def test_restores_globals_after_concluding_raises
    before = [Factbase.new, Time.now, {}, Judges::Options.new, Loog::NULL, 'previous-judge']
    $fb, $epoch, $global, $options, $loog, $judge = before
    Fbe.stub(:conclude, ->(**) { raise(Fbe::Error, 'Concluding failed') }) do
      result = self.class.new('test_ignores_globals').run
      assert_predicate(result, :error?)
    end
    after = [$fb, $epoch, $global, $options, $loog, $judge]
    before.zip(after).each do |expected, actual|
      assert_same(expected, actual)
    end
  end

  def test_follow_takes_as_value_equal_to_the_first_one
    assert_equal([7], followed_who('(and (exists foo) (as who assignee))'), 'The value of the query must win')
  end

  def test_follow_copies_all_values_without_as
    assert_equal([7, 8], followed_who('(exists foo)'), 'Without a rewrite every value must be copied')
  end

  def test_with_defaults
    $fb = Factbase.new
    $epoch = Time.now
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    $judge = 'judge-defaults'
    Fbe.conclude do
      quota_unaware
    end
  end

  def test_draw
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $fb.insert.foo = 1
    $fb.insert.bar = 2
    Fbe.conclude(judge: 'judge-one') do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo + 1
        'Something funny and long enough to pass the requirements: long and long and long and long and long and long.'
      end
    end
    f = $fb.query('(exists sum)').each.to_a[0]
    assert_equal(2, f.sum)
    assert_equal('judge-one', f.what)
    assert_includes(f.details, 'funny')
  end

  def test_class_docstring_example_works_as_written
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new(['testing=true'])
    $judge = 'judge-two'
    $fb.insert.bad = 1
    Fbe.conclude do
      on('(exists bad)')
      follow('when')
      draw do |n, _b|
        n.good = 'yes!'
        'A bad fact was found and a good fact was created for it.'
      end
    end
    f = $fb.query('(exists good)').each.to_a[0]
    assert_equal('yes!', f.good)
  end

  def test_draw_method_docstring_example_works_as_written
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new(['testing=true'])
    $judge = 'judge-three'
    $fb.insert.win = 1
    Fbe.conclude do
      on('(exists win)')
      follow('win when')
      draw do |n, _w|
        n.reward = 10
        'A win fact was found and a reward fact was created for it.'
      end
    end
    f = $fb.query('(exists reward)').each.to_a[0]
    assert_equal(10, f.reward)
  end

  def test_consider_method_docstring_example_works_as_written
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new(['testing=true'])
    $judge = 'judge-four'
    $fb.insert.foo = 1
    Fbe.conclude do
      on('(always)')
      consider do |f|
        f.when = Time.now
      end
    end
    f = $fb.query('(exists when)').each.to_a[0]
    refute_nil(f)
  end

  def test_draw_with_rollback
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $fb.insert.foo = 1
    Fbe.conclude(judge: 'judge-one') do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.hello = prev.foo
        throw(:rollback)
      end
    end
    assert_equal(1, $fb.size)
  end

  def test_consider
    $epoch = Time.now
    fb = Factbase.new
    fb.insert.foo = 1
    options = Judges::Options.new
    Fbe.conclude(fb:, judge: 'issue-was-closed', loog: Loog::NULL, options:, global: {}) do
      quota_unaware
      on('(exists foo)')
      consider do |_prev|
        fb.insert.bar = 42
      end
    end
    f = fb.query('(exists bar)').each.to_a[0]
    assert_equal(42, f.bar)
  end

  def test_consider_commits_each_matching_fact
    [false, true].each do |decorated|
      options = Judges::Options.new
      fb = Factbase.new
      fb = Fbe.fb(fb:, global: {}, options:, loog: Loog::NULL) if decorated
      2.times { fb.insert.foo = 1 }
      visited = []
      Fbe.conclude(fb:, judge: 'x', loog: Loog::NULL, options:, global: {}, epoch: Time.now) do
        quota_unaware
        on('(and (exists foo) (absent bar) (as value foo))')
        consider do |f|
          visited << f.value
          f.bar = f.value + 1
        end
      end
      assert_equal([1, 1], visited)
      assert_equal([2, 2], fb.query('(exists bar)').each.map(&:bar))
    end
  end

  def test_consider_rolls_back_fact_writes
    [false, true].each do |decorated|
      options = Judges::Options.new
      fb = Factbase.new
      fb = Fbe.fb(fb:, global: {}, options:, loog: Loog::NULL) if decorated
      2.times { fb.insert.foo = 1 }
      visited = []
      Fbe.conclude(fb:, judge: 'x', loog: Loog::NULL, options:, global: {}, epoch: Time.now) do
        quota_unaware
        on('(exists foo)')
        consider do |f|
          visited << f.foo
          f.foo = 2
          f.bar = 3
          throw(:rollback)
        end
      end
      assert_equal([1, 1], visited)
      assert_equal([[1], [1]], fb.query('(exists foo)').each.map { |f| f['foo'] })
      assert_equal(0, fb.query('(exists bar)').each.count)
    end
  end

  def test_consider_rolls_back_fact_writes_on_exception
    fb = Factbase.new
    fb.insert.foo = 1
    error =
      assert_raises(RuntimeError) do
        Fbe.conclude(fb:, judge: 'x', loog: Loog::NULL, options: Judges::Options.new, global: {}, epoch: Time.now) do
          quota_unaware
          on('(exists foo)')
          consider do |f|
            f.foo = 2
            f.bar = 3
            raise(RuntimeError, 'Abort consideration')
          end
        end
      end
    assert_equal('Abort consideration', error.message)
    assert_equal([1], fb.query('(exists foo)').first['foo'])
    assert_equal(0, fb.query('(exists bar)').each.count)
  end

  def test_consider_visits_every_fact_once_when_block_recreates_it
    $epoch = Time.now
    fb = Factbase.new
    5.times do |i|
      f = fb.insert
      f._id = i
      f.what = 'x'
      f.tag = 'old'
    end
    visited = []
    Fbe.conclude(fb:, judge: 'x', loog: Loog::NULL, options: Judges::Options.new, global: {}) do
      quota_unaware
      on("(eq what 'x')")
      consider do |f|
        visited << f._id
        Fbe.overwrite(f, 'tag', 'new', fb:)
      end
    end
    assert_equal([0, 1, 2, 3, 4], visited.sort)
  end

  def test_considers_until_quota
    $epoch = Time.now
    WebMock.disable_net_connect!
    fb = Factbase.new
    5.times do
      fb.insert.foo = 1
    end
    options = Judges::Options.new
    stub_request(:get, %r{https://api.github.com/users/.*}).to_return(
      {
        body: { id: rand(100) }.to_json,
        headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '999' }
      },
      {
        body: { id: rand(100) }.to_json,
        headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '9' }
      }
    )
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":101}}', headers: { 'X-RateLimit-Remaining' => '101' } }
    )
    global = {}
    o = Fbe.octo(loog: Loog::NULL, options:, global:)
    Fbe.conclude(fb:, judge: 'boom', loog: Loog::NULL, options:, global:) do
      on('(exists foo)')
      consider do |f|
        f.bar = o.user("user-#{rand(100)}")[:id]
      end
    end
    assert_equal(2, fb.query('(exists bar)').each.to_a.size)
  end

  def test_ignores_globals
    $fb = Factbase.new
    $fb.insert.foo = 1
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    fb = Factbase.new
    fb.insert.foo = 1
    Fbe.conclude(fb:, judge: 'judge-xxx', loog: Loog::NULL, global: {}, options: Judges::Options.new) do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo + 1
        'something funny'
      end
    end
    assert_equal(1, $fb.size, 'global factbase grew although another one was given')
  end

  def test_draws_into_given_factbase_despite_global_one
    $fb = Factbase.new
    $fb.insert.foo = 1
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    fb = Factbase.new
    fb.insert.foo = 1
    Fbe.conclude(fb:, judge: 'judge-given', loog: Loog::NULL, global: {}, options: Judges::Options.new) do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo + 1
        'A fact was drawn into the factbase that was given as an argument.'
      end
    end
    assert_equal(2, fb.size, 'given factbase did not grow although a global one was set')
  end

  def test_considers_only_given_factbase_despite_global_one
    seed = Random.new_seed
    $fb = Factbase.new
    Random.new(seed).rand(2..9).times { $fb.insert.foo = 1 }
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    fb = Factbase.new
    fb.insert.foo = 1
    count = 0
    Fbe.conclude(fb:, judge: 'judge-given', loog: Loog::NULL, global: {}, options: Judges::Options.new) do
      quota_unaware
      on('(exists foo)')
      consider { |_f| count += 1 }
    end
    assert_equal(1, count, "facts of the global factbase were considered too, seed #{seed}")
  end

  def test_names_drawn_fact_after_given_judge_despite_global_one
    seed = Random.new_seed
    judge = "судья-#{Random.new(seed).rand(1_000_000)}"
    $judge = 'глобальный-судья'
    $fb = Factbase.new
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $global = {}
    fb = Factbase.new
    fb.insert.foo = 1
    Fbe.conclude(fb:, judge:, loog: Loog::NULL, global: {}, options: Judges::Options.new) do
      quota_unaware
      on('(exists foo)')
      draw do |n, _prev|
        n.bar = 1
        'A fact was drawn under the judge that was given as an argument.'
      end
    end
    assert_equal(
      judge, fb.query('(exists bar)').each.to_a[0].what,
      "drawn fact is not named after the given judge, seed #{seed}"
    )
  end

  def test_respects_lifetime
    fb = Factbase.new
    fb.insert.foo = 42
    options = Judges::Options.new('lifetime=1')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, epoch: Time.now - 60) do
      quota_unaware
      on('(exists foo)')
      draw do
        sleep(999)
      end
    end
    assert_equal(1, fb.size)
  end

  def test_draws_when_unaware_of_an_expired_lifetime
    fb = Factbase.new
    fb.insert.foo = 42
    options = Judges::Options.new('lifetime=1')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, epoch: Time.now - 60) do
      quota_unaware
      lifetime_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo
        'A long enough description to satisfy the requirements of the draw.'
      end
    end
    assert_equal(1, fb.query('(exists sum)').each.to_a.size)
  end

  def test_respects_timeout
    fb = Factbase.new
    fb.insert.foo = 42
    options = Judges::Options.new('timeout=1')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, kickoff: Time.now - 60) do
      quota_unaware
      on('(exists foo)')
      draw do
        sleep(999)
      end
    end
    assert_equal(1, fb.size)
  end

  def test_slot_stops_before_timeout_overrun
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 2
    options = Judges::Options.new('timeout=10')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, kickoff: Time.now - 5, slot: 6) do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo
        'A long enough description to satisfy the requirements of the draw.'
      end
    end
    assert_equal(0, fb.query('(exists sum)').each.to_a.size)
  end

  def test_slot_stops_before_lifetime_overrun
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 2
    options = Judges::Options.new('lifetime=10')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, epoch: Time.now - 5, slot: 6) do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo
        'A long enough description to satisfy the requirements of the draw.'
      end
    end
    assert_equal(0, fb.query('(exists sum)').each.to_a.size)
  end

  def test_slot_is_reserved_on_top_of_over_margin
    [['timeout=100', { kickoff: Time.now - 85 }], ['lifetime=100', { epoch: Time.now - 85 }]].each do |opt, start|
      fb = Factbase.new
      fb.insert.foo = 1
      options = Judges::Options.new(opt)
      Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, slot: 6, **start) do
        quota_unaware
        on('(exists foo)')
        draw do |n, prev|
          n.sum = prev.foo
          'A long enough description to satisfy the requirements of the draw.'
        end
      end
      assert_equal(0, fb.query('(exists sum)').each.to_a.size, opt)
    end
  end

  def test_default_slot_does_not_stop_early
    fb = Factbase.new
    fb.insert.foo = 1
    options = Judges::Options.new('timeout=10')
    Fbe.conclude(fb:, judge: 'x', options:, global: {}, loog: Loog::NULL, kickoff: Time.now) do
      quota_unaware
      on('(exists foo)')
      draw do |n, prev|
        n.sum = prev.foo
        'A long enough description to satisfy the requirements of the draw.'
      end
    end
    assert_equal(1, fb.query('(exists sum)').each.to_a.size)
  end

  def test_draw_block_returning_non_string_does_not_crash
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $fb.insert.foo = 1
    Fbe.conclude(judge: 'judge-non-string') do
      quota_unaware
      on('(exists foo)')
      draw do |n, _prev|
        n.score = 42
      end
    end
    f = $fb.query('(exists score)').each.to_a[0]
    assert_equal(42, f.score)
  end

  def test_draw_does_not_keep_empty_fact
    [Factbase.new, Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)].each do |fb|
      fb.insert.foo = 1
      Fbe.conclude(fb:, judge: 'judge-empty', options: Judges::Options.new, global: {}, loog: Loog::NULL) do
        quota_unaware
        on('(exists foo)')
        draw { |_n, _prev| nil }
      end
      assert_equal(1, fb.size)
    end
  end

  def test_follow_multivalued
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    f = $fb.insert
    f.foo = 1
    f.tags = 'a'
    f.tags = 'b'
    f.tags = 'c'
    Fbe.conclude(judge: 'judge-follow') do
      quota_unaware
      on('(exists foo)')
      follow('tags')
      draw do |n, _prev|
        n.processed = 'yes'
        'Some long description that satisfies the twenty five chars minimum.'
      end
    end
    n = $fb.query('(eq processed "yes")').each.to_a[0]
    assert_equal(%w[a b c], n['tags'])
  end

  def test_follow_honors_as_rewrite
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    f = $fb.insert
    f.foo = 1
    f.who = 777
    f.assignee = 4536
    Fbe.conclude(judge: 'judge-follow') do
      quota_unaware
      on('(and (exists foo) (as who assignee))')
      follow('who')
      draw do |n, _prev|
        n.processed = 'yes'
        'Some long description that satisfies the twenty five chars minimum.'
      end
    end
    n = $fb.query('(eq processed "yes")').each.to_a[0]
    assert_equal([4536], n['who'])
  end

  def test_follow_skips_missing_property
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    f = $fb.insert
    f.foo = 1
    Fbe.conclude(judge: 'judge-follow') do
      quota_unaware
      on('(exists foo)')
      follow('absent')
      draw do |n, _prev|
        n.processed = 'yes'
        'Some long description that satisfies the twenty five chars minimum.'
      end
    end
    n = $fb.query('(eq processed "yes")').each.to_a[0]
    assert_nil(n['absent'])
  end

  def test_follow_raises_on_second_call
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $fb.insert.foo = 1
    assert_raises(Fbe::Error) do
      Fbe.conclude(judge: 'judge-follow') do
        quota_unaware
        on('(exists foo)')
        follow('tags')
        follow('other')
        draw do |n, _prev|
          n.processed = 'yes'
          'Some long description that satisfies the twenty five chars minimum.'
        end
      end
    end
  end

  def test_follow_refuses_properties_set_by_judge
    %w[what details].each do |prop|
      fb = Factbase.new
      fb.insert.foo = 1
      e =
        assert_raises(Fbe::Error, prop) do
          Fbe.conclude(fb:, judge: 'judge-follow', options: Judges::Options.new, global: {}, loog: Loog::NULL) do
            quota_unaware
            on('(exists foo)')
            follow("foo #{prop}")
          end
        end
      assert_includes(e.message, "Can't follow #{prop}", prop)
    end
  end

  def test_follow_raises_on_second_call_after_empty_one
    $fb = Factbase.new
    $global = {}
    $epoch = Time.now
    $loog = Loog::NULL
    $options = Judges::Options.new
    $fb.insert.foo = 1
    assert_raises(Fbe::Error) do
      Fbe.conclude(judge: 'judge-follow') do
        quota_unaware
        on('(exists foo)')
        follow('')
        follow('when')
        draw do |n, _prev|
          n.processed = 'yes'
          'Some long description that satisfies the twenty five chars minimum.'
        end
      end
    end
  end

  def test_catch_fbe_off_quota_exception_correctly
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":100}}', headers: { 'X-RateLimit-Remaining' => '100' } }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/baz').to_return(
      body: { id: 43 }.to_json, headers: { 'Content-Type': 'application/json' }
    ).times(1000).then.to_raise(StandardError.new('No more https://api.github.com/repos/foo/baz'))
    global = {}
    loog = Loog::NULL
    options = Judges::Options.new(['repositories=foo/bar'])
    octo = Fbe.octo(options:, global:, loog:)
    fb = Fbe.fb(fb: Factbase.new, global:, options:, loog:)
    fb.insert.foo = 42
    count = 0
    Fbe.conclude(fb:, loog:, global:, options:, epoch: Time.now, kickoff: Time.now, judge: 'judge') do
      on('(exists foo)')
      consider do |_|
        1000.times do
          octo.repository('foo/baz')
          count += 1
        end
      end
    end
    assert_equal(51, count)
  end

  private

  def followed_who(query)
    fb = Factbase.new
    f = fb.insert
    f.foo = 1
    f.who = 7
    f.who = 8
    f.assignee = 7
    Fbe.conclude(fb:, judge: 'judge-x', loog: Loog::NULL, options: Judges::Options.new, global: {}) do
      quota_unaware
      on(query)
      follow('who')
      draw do |n, _prev|
        n.processed = 'yes'
        'Some long description that satisfies the twenty five chars minimum.'
      end
    end
    fb.query('(exists processed)').each.first['who']
  end
end
