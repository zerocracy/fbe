# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/iterate'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestIterate < Fbe::Test
  def test_convenience_documented_example
    assert_documented_example('Iterate through repositories processing issues', 'issue', 'issues_iterator')
  end

  def test_class_documented_example
    assert_documented_example('Processing pull requests with state management', 'pull_request', 'pull_requests')
  end

  def test_quota_unaware_runs_while_off_quota
    assert_equal([1], scanned_off_quota { quota_unaware }, 'An unaware iterator must still reach its block')
  end

  def test_quota_aware_stops_while_off_quota
    assert_empty(scanned_off_quota { nil }, 'An aware iterator must stop')
  end

  def test_simple
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('labels_were_scanned')
      by('(agg (always) (max foo))')
      repeats(2)
      over do |_repository, foo|
        f = fb.insert
        f.foo = foo + 1
        f.foo
      end
    end
    assert_equal(4, fb.size)
  end

  def test_stops_on_timeout
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true', 'lifetime=1'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    Fbe.iterate(fb:, loog: Loog::VERBOSE, options: opts, global: {}, epoch: Time.now - 60, kickoff: Time.now) do
      as('labels_were_scanned')
      by('(agg (always) (max foo))')
      repeats(2)
      over do |i|
        sleep(999)
        i
      end
    end
    assert_equal(1, fb.size)
  end

  def test_many_repeats
    opts = Judges::Options.new(['repositories=foo/bar,foo/second', 'testing=true'])
    cycles = 0
    reps = 5
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('labels_were_scanned')
      by('(plus 1 1)')
      repeats(reps)
      over do |_, nxt|
        cycles += 1
        nxt
      end
    end
    assert_equal(reps * 2, cycles)
  end

  def test_with_restart
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    cycles = 0
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    f = fb.insert
    f.foo = 42
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('labels_were_scanned')
      by('(agg (and (eq foo 42) (not (exists bar))) (max foo))')
      repeats(10)
      over do |_, nxt|
        cycles += 1
        f.bar = 1
        nxt
      end
    end
    assert_equal(1, cycles)
  end

  def test_quota_aware_continues_when_quota_available
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    cycles = 0
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('quota_test')
      by('(plus 1 1)')
      repeats(5)
      over do |_, nxt|
        cycles += 1
        nxt + 1
      end
    end
    assert_equal(5, cycles)
  end

  def test_raises_when_label_not_set
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        by('(plus 1 1)')
        over { |_, nxt| nxt }
      end
    end
  end

  def test_raises_when_label_not_in_snake_case
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    e =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
          as('kebab-case')
          by('(plus 1 1)')
          over { |_, nxt| nxt }
        end
      end
    assert_includes(e.message, "Wrong label format 'kebab-case'")
  end

  def test_raises_when_since_is_not_an_integer
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    e =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
          since!('abc')
        end
      end
    assert_equal('The "since" must be an Integer', e.message)
  end

  def test_raises_when_label_clashes_with_marker_property
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    %w[what where repository].each do |label|
      e =
        assert_raises(Fbe::Error, label) do
          Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
            as(label)
            by('(plus 1 1)')
            over { |_, nxt| nxt }
          end
        end
      assert_includes(e.message, 'clashes', label)
    end
  end

  def test_raises_when_label_is_a_system_property
    seed = Random.new_seed
    rnd = Random.new(seed)
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(Fbe::Error, "a system property was accepted as a label, seed #{seed}") do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as(%w[_id _time _version _job].sample(random: rnd))
        by('(plus 1 1)')
        over { |_, nxt| nxt }
      end
    end
  end

  def test_raises_when_label_starts_with_underscore
    seed = Random.new_seed
    rnd = Random.new(seed)
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(Fbe::Error, "a label with a leading underscore was accepted, seed #{seed}") do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as("_#{('a'..'z').to_a.sample(rnd.rand(1..40), random: rnd).join}")
        by('(plus 1 1)')
        over { |_, nxt| nxt }
      end
    end
  end

  def test_stores_cursor_under_label_with_inner_underscore
    seed = Random.new_seed
    rnd = Random.new(seed)
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    label = "x#{rnd.rand(1000)}_#{('a'..'z').to_a.sample(rnd.rand(1..40), random: rnd).join}"
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as(label)
      by('(plus 1 1)')
      over { |_, nxt| nxt }
    end
    marker = fb.query("(eq what 'iterate')").each.first
    assert_equal([2], marker[label], "label #{label} lost the cursor, seed #{seed}")
  end

  def test_raises_when_query_not_set
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('no_query_test')
        over { |_, nxt| nxt }
      end
    end
  end

  def test_raises_when_block_returns_non_integer
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('non_integer_test')
        by('(plus 1 1)')
        over { |_, _| 'not-an-integer' }
      end
    end
  end

  def test_reports_the_iterator_when_the_block_returns_nil
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.num = 10
    e =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
          as('nil_test')
          by('(agg (always) (max num))')
          repeats(1)
          over { |_, _| nil }
        end
      end
    assert_includes(e.message, 'Iterator must return an Integer')
    assert_empty(fb.query("(and (eq what 'iterate') (eq where 'github'))").each.to_a)
  end

  def test_writes_no_marker_when_the_block_returns_a_string
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.num = 10
    assert_raises(Fbe::Error) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('string_test')
        by('(agg (always) (max num))')
        repeats(1)
        over { |_, _| 'not-an-integer' }
      end
    end
    assert_empty(fb.query("(and (eq what 'iterate') (eq where 'github'))").each.to_a)
  end

  def test_raises_when_label_set_twice
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('first_label')
        as('second_label')
      end
    end
  end

  def test_raises_when_query_set_twice
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        by('(plus 1 1)')
        by('(plus 2 2)')
      end
    end
  end

  def test_raises_when_repeats_is_nil
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('nil_repeats_test')
        by('(plus 1 1)')
        repeats(nil)
      end
    end
  end

  def test_raises_when_repeats_is_not_positive
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('zero_repeats_test')
        by('(plus 1 1)')
        repeats(0)
      end
    end
  end

  def test_rejects_wrong_repeats_type
    iterator = fresh_iterator
    error = assert_raises(Fbe::Error) { iterator.repeats(2.5) }
    assert_equal('The "repeats" must be an Integer, while Float provided', error.message)
  end

  def test_rejects_wrong_label_type
    error = assert_raises(Fbe::Error) { fresh_iterator.as(:marker) }
    assert_equal('Label must be a String, while Symbol provided', error.message)
  end

  def test_rejects_wrong_query_type
    error = assert_raises(Fbe::Error) { fresh_iterator.by(42) }
    assert_equal('Query must be a String, while Integer provided', error.message)
  end

  def test_rejects_empty_query
    error = assert_raises(Fbe::Error) { fresh_iterator.by('') }
    assert_equal('Query cannot be empty', error.message)
  end

  def test_rejects_empty_sort_field
    error = assert_raises(Fbe::Error) { fresh_iterator.sort_by('') }
    assert_equal('Sort field cannot be empty', error.message)
  end

  def test_raises_when_label_is_nil
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as(nil)
      end
    end
  end

  def test_raises_when_query_is_nil
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    assert_raises(StandardError) do
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        by(nil)
      end
    end
  end

  def test_persists_marker_facts
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.num = 10
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('marker_test')
      by('(agg (always) (max num))')
      repeats(1)
      over do |_, nxt|
        nxt + 5
      end
    end
    markers = fb.query("(and (eq what 'iterate') (eq where 'github'))").each.to_a
    assert_equal(1, markers.size)
    assert_equal(15, markers.first.marker_test)
  end

  def test_persists_marker_twice_on_a_plain_factbase
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Factbase.new
    fb.insert.num = 10
    run =
      lambda do
        Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
          as('marker_test')
          by('(agg (always) (max num))')
          repeats(1)
          over do |_, nxt|
            nxt + 5
          end
        end
      end
    run.call
    fb.insert.num = 20
    run.call
    markers = fb.query("(and (eq what 'iterate') (eq where 'github'))").each.to_a
    assert_equal(1, markers.size)
    assert_equal(25, markers.first.marker_test)
  end

  def test_keeps_the_marker_when_the_queue_is_exhausted
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.then do |f|
      f.what = 'iterate'
      f.where = 'github'
      f.repository = 3_861_188_962
      f.wrap_test = 10
    end
    fb.insert.num = 5
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('wrap_test')
      by('(agg (gt num $before) (min num))')
      repeats(10)
      over { |_, nxt| nxt }
    end
    assert_equal(10, fb.query("(eq what 'iterate')").each.to_a.first.wrap_test)
  end

  def test_multiple_repositories_with_different_progress
    opts = Judges::Options.new(['repositories=foo/bar,foo/baz', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    results = []
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('multi_repo_test')
      by('(plus 1 1)')
      repeats(2)
      over do |repo, nxt|
        results << [repo, nxt]
        nxt + 1
      end
    end
    assert_equal(4, results.size)
  end

  def test_goes_on_when_unaware_of_an_exhausted_budget
    base = ['repositories=foo/bar', 'testing=true']
    {
      'lifetime_unaware' => [['lifetime=1'], Time.now - 3600, Time.now],
      'timeout_unaware' => [['timeout=1'], Time.now, Time.now - 3600]
    }.each do |setter, (extra, epoch, kickoff)|
      opts = Judges::Options.new(base + extra)
      global = {}
      fb = Fbe.fb(fb: Factbase.new, global:, options: opts, loog: Loog::NULL)
      seen = []
      Fbe.iterate(fb:, loog: Loog::NULL, global:, options: opts, epoch:, kickoff:) do
        as('unaware')
        by('(plus $before 1)')
        repeats(1)
        public_send(setter)
        over do |_, nxt|
          seen << nxt
          nxt
        end
      end
      assert_equal(1, seen.size, "nothing was processed with #{setter}")
    end
  end

  def test_all_repos_restart_causes_exit
    opts = Judges::Options.new(['repositories=foo/bar,foo/baz', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    cycles = 0
    restarts = 0
    Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('all_restart_test')
      by('(agg (eq foo 123) (first foo))')
      repeats(10)
      over do |_, nxt|
        cycles += 1
        restarts += 1 if nxt.nil?
        nxt || 0
      end
    end
    assert_equal(0, cycles)
    assert_equal(0, restarts)
  end

  def test_all_markers_in_one_fact
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('first_marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        f = fb.insert
        f.foo = foo + 1
        f.foo
      end
    end
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('second_marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        f = fb.insert
        f.foo = foo + 1
        f.foo
      end
    end
    fb.query("(eq what 'iterate')").each.first.then do |f|
      refute_nil(f)
      assert_equal('github', f.where)
      assert_equal(3_861_188_962, f.repository)
      assert_equal(43, f.first_marker)
      assert_equal(44, f.second_marker)
    end
  end

  def test_all_markers_in_one_exists_fact # rubocop:disable Metrics/AbcSize
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.then do |f|
      f.what = 'iterate'
      f.where = 'github'
      f.repository = 3_861_188_962
      f.first_marker = 40
      f.second_marker = 20
    end
    fb.insert.foo = 42
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('first_marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        f = fb.insert
        f.foo = foo + 1
        f.foo
      end
    end
    fb.query("(eq what 'iterate')").each.first.then do |f|
      refute_nil(f)
      assert_equal('github', f.where)
      assert_equal(3_861_188_962, f.repository)
      assert_equal(43, f.first_marker)
      assert_equal(20, f.second_marker)
    end
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('second_marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        foo + 7
      end
    end
    fb.query("(eq what 'iterate')").each.first.then do |f|
      refute_nil(f)
      assert_equal('github', f.where)
      assert_equal(3_861_188_962, f.repository)
      assert_equal(43, f.first_marker)
      assert_equal(50, f.second_marker)
    end
  end

  def test_sort_by_visits_distinct_values_within_repeat_limit
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    [3, 2, 1, 2].each do |n|
      f = fb.insert
      f.what = 'issue'
      f.n = n
    end
    seen = []
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('distinct_values')
      by('(and (eq what "issue") (gt n $before))')
      sort_by('n')
      repeats(3)
      over do |_repository, n|
        seen << n
        n
      end
    end
    assert_equal([1, 2, 3], seen)
    assert_equal(3, fb.query('(eq what "iterate")').each.first.distinct_values)
  end

  def test_sort_by_orders_mixed_value_types
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    early = Time.utc(2024, 1, 1)
    late = Time.utc(2025, 1, 1)
    [late, 'beta', 10, 2.5, 'alpha', early, 2, 'alpha'].each do |rank|
      fb.insert.rank = rank
    end
    fb.insert.other = 'missing rank'
    seen = []
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('mixed_values')
      by('(always)')
      sort_by('rank')
      repeats(20)
      over do |_repository, rank|
        seen << rank
        seen.size
      end
    end
    assert_equal([2, 2.5, 10, 'alpha', 'beta', early, late], seen)
    assert_equal(seen.size, fb.query('(eq what "iterate")').each.first.mixed_values)
  end

  def test_sort_by_configuration # rubocop:disable Metrics/AbcSize
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    global = {}
    fb = Fbe.fb(fb: Factbase.new, global:, options: opts, loog: Loog::NULL)
    fb.insert.then do |f|
      f.what = 'iterate'
      f.where = 'github'
      f.repository = 3_861_188_962
      f.marker = 3
    end
    20.times do |i|
      fb.insert.then do |f|
        f.where = 'github'
        f.what = 'judge'
        f.repository = 3_861_188_962
        f.issue = i + 1
        f.prop = 'prop' if i.even?
      end
    end
    ex =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global:, epoch: Time.now, kickoff: Time.now) do
          sort_by(nil)
        end
      end
    assert_equal('Cannot set sort field to nil', ex.message)
    ex =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global:, epoch: Time.now, kickoff: Time.now) do
          sort_by(:issue)
        end
      end
    assert_equal('Sort field must be a String', ex.message)
    ex =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global:, epoch: Time.now, kickoff: Time.now) do
          sort_by('issue')
          sort_by('item')
        end
      end
    assert_equal('Sort field is already set', ex.message)
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global:, epoch: Time.now, kickoff: Time.now) do
      as('marker')
      sort_by('issue')
      by(
        "(and
            (gt issue $before)
            (eq repository $repository)
            (eq where 'github')
            (eq what 'judge')
            (empty (and (exists prop) (eq issue $issue))))"
      )
      repeats(100)
      over do |repository, issue|
        f =
          Fbe.if_absent(fb:, always: true) do |n|
            n.where = 'github'
            n.what = 'judge'
            n.issue = issue
            n.repository = repository
          end
        f.prop2 = 'prop2'
        issue
      end
    end
    assert_equal(9, fb.query('(and (eq what "judge") (exists prop2))').each.to_a.size)
    assert_equal(20, fb.query('(eq what "iterate")').each.to_a.first.marker)
    21.upto(30) do |i|
      fb.insert.then do |f|
        f.where = 'github'
        f.what = 'judge'
        f.repository = 3_861_188_962
        f.issue = i
      end
    end
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global:, epoch: Time.now, kickoff: Time.now) do
      as('marker')
      sort_by('issue')
      by(
        "(and
            (gt issue $before)
            (eq repository $repository)
            (eq where 'github')
            (eq what 'judge')
            (empty (and (exists prop) (eq issue $issue))))"
      )
      repeats(5)
      over do |repository, issue|
        f =
          Fbe.if_absent(fb:, always: true) do |n|
            n.where = 'github'
            n.what = 'judge'
            n.issue = issue
            n.repository = repository
          end
        f.prop3 = 'prop3'
        issue
      end
    end
    assert_equal(5, fb.query('(and (eq what "judge") (exists prop3))').each.to_a.size)
    assert_equal(25, fb.query('(eq what "iterate")').each.to_a.first.marker)
  end

  def test_custom_since
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    10.times { |i| fb.insert.num = i + 1 }
    results = []
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('since_test')
      by('(agg (and (gt num $before) (lte num 10)) (min num))')
      since!(5)
      repeats(10)
      over do |_, num|
        results << num
        num
      end
    end
    assert_equal([6, 7, 8, 9, 10], results)
  end

  def test_catch_fbe_off_quota_exception_correctly
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":103}}', headers: { 'X-RateLimit-Remaining' => '103' } }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(
      body: { id: 42 }.to_json, headers: { 'Content-Type': 'application/json' }
    ).times(3).then.to_raise(StandardError.new('No more https://api.github.com/repos/foo/bar'))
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
    Fbe.iterate(fb:, loog:, global:, options:, epoch: Time.now, kickoff: Time.now) do
      as('marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        1000.times do
          octo.repository('foo/baz')
          count += 1
        end
        foo
      end
    end
    assert_equal(52, count)
  end

  def test_with_exhausted_rate_limit
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":0}}', headers: { 'X-RateLimit-Remaining' => '0' } }
    )
    global = {}
    loog = Loog::NULL
    options = Judges::Options.new(['repositories=foo/bar'])
    octo = Fbe.octo(options:, global:, loog:)
    fb = Fbe.fb(fb: Factbase.new, global:, options:, loog:)
    fb.insert.foo = 42
    count = 0
    Fbe.iterate(fb:, loog:, global:, options:, epoch: Time.now, kickoff: Time.now) do
      as('marker')
      by('(agg (always) (max foo))')
      over do |_repository, foo|
        octo.repository('foo/baz')
        count += 1
        foo
      end
    end
    assert_equal(0, count)
  end

  def test_preserves_repo_and_item_context_when_block_raises
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    ex =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
          as('context_test')
          by('(agg (always) (max foo))')
          repeats(1)
          over do |_repository, _foo|
            raise(StandardError, 'boom')
          end
        end
      end
    assert_includes(ex.message, '42', "Expected message to contain item id, got: #{ex.message.inspect}")
    assert_match(/repo/i, ex.message, "Expected message to mention repo, got: #{ex.message.inspect}")
    assert_includes(ex.message, 'boom', "Expected original message preserved, got: #{ex.message.inspect}")
  end

  def test_wraps_octokit_error_as_fbe_error_with_context
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    err =
      Octokit::ServiceUnavailable.new(
        {
          status: 503,
          method: :get,
          url: 'https://api.github.com/',
          body: 'Service Unavailable',
          response_headers: {}
        }
      )
    ex =
      assert_raises(Fbe::Error) do
        Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
          as('octokit_context_test')
          by('(agg (always) (max foo))')
          repeats(1)
          over do |_repository, _foo|
            raise(err)
          end
        end
      end
    assert_includes(ex.message, '42', "Expected message to contain item id, got: #{ex.message.inspect}")
    assert_match(/repo/i, ex.message, "Expected message to mention repo, got: #{ex.message.inspect}")
    assert_includes(
      ex.message,
      err.message,
      "Expected original Octokit message preserved, got: #{ex.message.inspect}"
    )
  end

  def test_does_not_swallow_off_quota_when_block_raises
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    cycles = 0
    Fbe.iterate(fb:, loog: Loog::NULL, options: opts, global: {}, epoch: Time.now, kickoff: Time.now) do
      as('quota_in_block_test')
      by('(agg (always) (max foo))')
      repeats(5)
      over do |_repository, _foo|
        cycles += 1
        raise(Fbe::OffQuota, 'no more quota')
      end
    end
    assert_equal(1, cycles)
  end

  def test_continues_where_the_previous_run_stopped
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    [1, 2, 3].each do |n|
      f = fb.insert
      f.what = 'issue'
      f.n = n
    end
    runs = []
    3.times do
      seen = []
      Fbe.iterate(fb:, loog: Loog::NULL, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
        as('cursor_test')
        by('(agg (and (eq what "issue") (gt n $before)) (min n))')
        repeats(2)
        over do |_, nxt|
          seen << nxt
          nxt
        end
      end
      runs << seen
    end
    assert_equal([[1, 2], [3], []], runs)
  end

  def test_quits_on_seen_check_when_every_repo_restarts_after_work
    opts = Judges::Options.new(['repositories=foo/bar,foo/baz', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    fb.insert.foo = 42
    loog = Loog::Buffer.new(level: Logger::DEBUG)
    seen = []
    Fbe.iterate(fb:, loog:, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('restart_after_work_test')
      by('(agg (and (eq foo 42) (gt foo $before)) (max foo))')
      repeats(10)
      over do |repo, nxt|
        seen << repo
        nxt
      end
    end
    assert_equal([1, 1], seen.tally.values, 'each repository was not visited once before its restart')
    assert_includes(loog.to_s, 'No more repos to scan', 'the loop did not stop on the seen check')
  end

  def test_quits_on_seen_check_when_every_repo_restarts_at_once
    opts = Judges::Options.new(['repositories=foo/bar,foo/baz', 'testing=true'])
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: opts, loog: Loog::NULL)
    loog = Loog::Buffer.new(level: Logger::DEBUG)
    Fbe.iterate(fb:, loog:, global: {}, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('restart_at_once_test')
      by('(agg (eq foo 1) (first foo))')
      repeats(3)
      over { |_, nxt| nxt }
    end
    assert_includes(loog.to_s, 'No more repos to scan', 'the loop did not stop on the seen check')
  end

  private

  def assert_documented_example(title, what, label)
    saved = [$fb, $loog, $options, $global]
    options = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    loog = Loog::Buffer.new
    global = {}
    fb = Factbase.new
    [3, 1, 2].each do |number|
      fb.insert.then do |fact|
        fact.what = what
        fact.number = number
        fact.repository = 3_861_188_962
      end
    end
    context = Object.new.instance_eval { binding }
    { fb:, loog:, options:, global:, epoch: Time.now, kickoff: Time.now }.each do |key, value|
      context.local_variable_set(key, value)
    end
    source = File.read(File.expand_path('../../lib/fbe/iterate.rb', __dir__))
    code = source.match(/# @example #{Regexp.escape(title)}\n((?:#   .*\n)+)/)[1]
    $fb = fb
    $loog = loog
    $options = options
    $global = global
    context.eval(code.lines.map { |line| line.delete_prefix('#   ') }.join)
    assert_equal(3, fb.query('(eq what "iterate")').each.first[label].first)
    assert_equal(%w[1 2 3], loog.to_s.scan(/Processing .* #(\d+) in repository/).flatten)
  ensure
    $fb, $loog, $options, $global = saved
  end

  def scanned_off_quota(&setup)
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    global = {}
    fb = Fbe.fb(fb: Factbase.new, global:, options: opts, loog: Loog::NULL)
    fb.insert.num = 1
    octo = Fbe.octo(loog: Loog::NULL, options: opts, global:)
    def octo.off_quota?(**) = true
    seen = []
    Fbe.iterate(fb:, loog: Loog::NULL, global:, options: opts, epoch: Time.now, kickoff: Time.now) do
      as('scan')
      by('(agg (gt num $before) (min num))')
      instance_eval(&setup)
      repeats(1)
      over do |_, n|
        seen << n
        n
      end
    end
    seen
  end

  def fresh_iterator
    opts = Judges::Options.new(['repositories=foo/bar', 'testing=true'])
    Fbe::Iterate.new(
      fb: Factbase.new, loog: Loog::NULL, options: opts, global: {},
      epoch: Time.now, kickoff: Time.now
    )
  end
end
