# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fbe/tombstone'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestTombstone < Fbe::Test
  def test_simple
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    where = 'github'
    ts.bury!(where, 41, 13)
    ts.bury!(where, 42, 13)
    ts.bury!(where, 42, 999)
    assert(ts.has?(where, 41, 13))
    assert(ts.has?(where, 42, 999))
    refute(ts.has?(where, 8, 7))
    refute(ts.has?(where, 43, 999))
    refute(ts.has?(where, 43, 990))
  end

  def test_on_empty
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    where = 'github'
    refute(ts.has?(where, 8, 7))
  end

  def test_bury_twice
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    where = 'github'
    2.times { ts.bury!(where, 42, 7) }
    assert(ts.has?(where, 42, 7))
  end

  def test_list_all_issues
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    where = 'github'
    ts.bury!(where, 42, 7)
    ts.bury!(where, 42, 8)
    ts.bury!(where, 42, 66)
    all = ts.issues(where, 42)
    assert_equal(3, all.size)
    assert_includes(all, 7)
    assert_includes(all, 8)
    assert_includes(all, 66)
    refute_includes(all, 9)
  end

  def test_merges_them
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    where = 'github'
    ts.bury!(where, 42, 13)
    ts.bury!(where, 42, 18)
    ts.bury!(where, 42, 14)
    ts.bury!(where, 42, [17, 15, 16])
    assert(ts.has?(where, 42, 16))
    assert(ts.has?(where, 42, [16, 18]))
    refute(ts.has?(where, 42, 22))
  end

  def test_merge_complex_ranges
    where = 'github'
    repo = 42
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.what = 'tombstone'
      f.where = where
      f.repository = repo
      Fbe.overwrite(f, 'issues', %w[4-4 4-5 5-6 5-5 4-6 10-14], fb:)
    end
    ts = Fbe::Tombstone.new(fb:)
    ts.bury!(where, repo, 5)
    f = fb.query('(always)').each.first
    assert_equal(%w[4-6 10-14], f['issues'])
    Fbe.overwrite(f, 'issues', %w[14-15 8-8 4-5 4-4 5-6 5-5 4-6 10-13], fb:)
    ts.bury!(where, repo, 20)
    assert_equal(%w[4-6 8 10-15 20], fb.query('(always)').each.first['issues'])
  end

  def test_keeps_range_end_after_burying_issue_inside_it
    seed = Random.new_seed
    rng = Random.new(seed)
    repo = rng.rand(1..99_999)
    lo = rng.rand(1..1_000)
    hi = lo + rng.rand(2..50)
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', repo, (lo..hi).to_a)
    ts.bury!('github', repo, rng.rand((lo + 1)..(hi - 1)))
    assert(ts.has?('github', repo, hi), "issue ##{hi} was unburied by an issue inside #{lo}-#{hi}, seed #{seed}")
  end

  def test_lists_whole_range_after_burying_issue_inside_it
    seed = Random.new_seed
    rng = Random.new(seed)
    repo = rng.rand(1..99_999)
    lo = rng.rand(1..1_000)
    hi = lo + rng.rand(2..50)
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', repo, (lo..hi).to_a)
    ts.bury!('github', repo, rng.rand((lo + 1)..(hi - 1)))
    assert_equal((lo..hi).to_a, ts.issues('github', repo), "range #{lo}-#{hi} shrank, seed #{seed}")
  end

  def test_keeps_both_ranges_after_burying_issue_inside_first
    seed = Random.new_seed
    rng = Random.new(seed)
    repo = rng.rand(1..99_999)
    lo = rng.rand(1..1_000)
    hi = lo + rng.rand(2..50)
    far = hi + rng.rand(2..50)
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', repo, (lo..hi).to_a + (far..(far + 3)).to_a)
    ts.bury!('github', repo, rng.rand((lo + 1)..(hi - 1)))
    assert_equal(
      (lo..hi).to_a + (far..(far + 3)).to_a, ts.issues('github', repo),
      "ranges #{lo}-#{hi} and #{far}-#{far + 3} changed, seed #{seed}"
    )
  end

  def test_uses_large_random_range
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    arg = nil
    callable =
      lambda do |n|
        arg = n
        42
      end
    SecureRandom.stub(:random_number, callable) do
      ts.bury!('github', 42, 1)
      ts.bury!('github', 43, 1)
      ts.bury!('github', 44, 1)
    end
    assert_equal(9_999_999_999_999, arg, 'the SecureRandom range must be the large 10T value to avoid _id collisions')
    ids = fb.query("(and (eq what 'tombstone'))").map { |f| f[:_id] }
    ids.uniq!
    assert_equal(1, ids.size, 'stubbed random_number returns same value, all get same _id')
  end

  def test_store_single_issues_without_turning_them_into_pairs
    where = 'github'
    repo = 42
    fb = Factbase.new
    fb.insert.then do |f|
      f._id = 1
      f.what = 'tombstone'
      f.where = where
      f.repository = repo
      Fbe.overwrite(f, 'issues', %w[207 209-209 211-211 214-214 216-220 224-224 227-227 230], fb:)
    end
    ts = Fbe::Tombstone.new(fb:)
    ts.bury!(where, repo, 226)
    f = fb.query('(always)').each.first
    assert_equal(%w[207 209 211 214 216-220 224 226-227 230], f['issues'])
    assert(ts.has?(where, repo, 216))
    assert(ts.has?(where, repo, 217))
    assert(ts.has?(where, repo, 218))
    assert(ts.has?(where, repo, 220))
    refute(ts.has?(where, repo, 206))
    refute(ts.has?(where, repo, 215))
    refute(ts.has?(where, repo, 221))
    refute(ts.has?(where, repo, 231))
  end

  def test_empty_list_is_not_buried
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    ts.bury!('github', 42, 5)
    refute(ts.has?('github', 42, []))
    refute(ts.has?('github', 43, []))
  end

  def test_empty_bury_does_not_create_a_tombstone
    fb = Factbase.new
    ts = Fbe::Tombstone.new(fb:)
    ts.bury!('github', 42, [])
    assert_equal(0, fb.size)
  end

  def test_cannot_bury_string_member
    seed = Random.new_seed
    member = "ж#{Random.new(seed).rand(1..10_000)}"
    tombstone = Fbe::Tombstone.new(fb: Factbase.new)
    assert_raises(Fbe::Error, "string member #{member.inspect} is buried, seed is #{seed}") do
      tombstone.bury!('github', 42, [7, member])
    end
  end

  def test_cannot_bury_nil_member
    seed = Random.new_seed
    repo = Random.new(seed).rand(1..10_000)
    tombstone = Fbe::Tombstone.new(fb: Factbase.new)
    assert_raises(Fbe::Error, "nil member is buried in repo #{repo}, seed is #{seed}") do
      tombstone.bury!('github', repo, [nil])
    end
  end

  def test_cannot_check_string_member
    seed = Random.new_seed
    member = "ж#{Random.new(seed).rand(1..10_000)}"
    tombstone = Fbe::Tombstone.new(fb: Factbase.new)
    tombstone.bury!('github', 42, 7)
    assert_raises(Fbe::Error, "string member #{member.inspect} is checked, seed is #{seed}") do
      tombstone.has?('github', 42, [7, member])
    end
  end

  def test_cannot_check_nil_member
    seed = Random.new_seed
    repo = Random.new(seed).rand(1..10_000)
    tombstone = Fbe::Tombstone.new(fb: Factbase.new)
    tombstone.bury!('github', repo, 7)
    assert_raises(Fbe::Error, "nil member is checked in repo #{repo}, seed is #{seed}") do
      tombstone.has?('github', repo, [nil])
    end
  end

  def test_cannot_check_negative_member
    seed = Random.new_seed
    member = -Random.new(seed).rand(1..10_000)
    tombstone = Fbe::Tombstone.new(fb: Factbase.new)
    tombstone.bury!('github', 42, 7)
    assert_raises(Fbe::Error, "negative member #{member} is checked, seed is #{seed}") do
      tombstone.has?('github', 42, [member])
    end
  end

  def test_refuses_arguments_of_wrong_types
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    where = 'The type of "where" is not String'
    repo = 'The type of "repo" is not Integer'
    issue = 'The type of "issue" is neither Integer nor Array'
    assert_equal(where, assert_raises(Fbe::Error) { ts.issues(:github, 42) }.message)
    assert_equal(where, assert_raises(Fbe::Error) { ts.bury!(:github, 42, 7) }.message)
    assert_equal(where, assert_raises(Fbe::Error) { ts.has?(:github, 42, 7) }.message)
    assert_equal(repo, assert_raises(Fbe::Error) { ts.issues('github', '42') }.message)
    assert_equal(repo, assert_raises(Fbe::Error) { ts.bury!('github', '42', 7) }.message)
    assert_equal(repo, assert_raises(Fbe::Error) { ts.has?('github', '42', 7) }.message)
    assert_equal(issue, assert_raises(Fbe::Error) { ts.bury!('github', 42, '7') }.message)
    assert_equal(issue, assert_raises(Fbe::Error) { ts.has?('github', 42, '7') }.message)
  end

  def test_dont_touch_factbase_when_member_is_invalid
    seed = Random.new_seed
    member = "ж#{Random.new(seed).rand(1..10_000)}"
    fb = Factbase.new
    begin
      Fbe::Tombstone.new(fb:).bury!('github', 42, [member])
    rescue Fbe::Error
      nil
    end
    assert_equal(0, fb.size, "factbase is touched by member #{member.inspect}, seed is #{seed}")
  end

  def test_keeps_wider_range_when_burying_a_range_inside_it
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', 1, (1..10).to_a)
    ts.bury!('github', 1, [3, 4, 5])
    assert_equal((1..10).to_a, ts.issues('github', 1), 'the wider range was cut')
  end

  def test_keeps_wider_range_when_burying_one_number_inside_it
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', 1, (1..10).to_a)
    ts.bury!('github', 1, 5)
    assert(ts.has?('github', 1, 10), 'the end of the wider range came back to life')
  end

  def test_keeps_both_ranges_when_burying_inside_the_second_one
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', 1, [1, 2, 3])
    ts.bury!('github', 1, (20..30).to_a)
    ts.bury!('github', 1, 25)
    assert_equal([1, 2, 3, *20..30], ts.issues('github', 1), 'the ranges were not kept as they were')
    refute(ts.has?('github', 1, 10), 'a number between the ranges was buried')
  end

  def test_extends_range_when_burying_a_range_that_overlaps_its_end
    ts = Fbe::Tombstone.new(fb: Factbase.new)
    ts.bury!('github', 1, (1..10).to_a)
    ts.bury!('github', 1, (8..15).to_a)
    assert_equal((1..15).to_a, ts.issues('github', 1), 'the range was not extended')
    refute(ts.has?('github', 1, 16), 'a number after the range was buried')
  end
end
