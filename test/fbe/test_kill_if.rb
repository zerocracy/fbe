# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fbe/fb'
require_relative '../../lib/fbe/kill_if'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestKillIf < Fbe::Test
  def test_deletes_more_facts_than_one_query_holds
    fb = Factbase.new
    120.times { |i| fb.insert._id = i + 1 }
    fb.insert._id = 500
    deleted = Fbe.kill_if(fb.query('(lt _id 121)').each.to_a, fb:)
    assert_equal(120, deleted, 'All the facts of every slice must be counted')
    assert_equal(1, fb.size, 'The other fact must stay')
  end

  def test_refuses_to_delete_the_rejected_fact_with_the_same_identifier
    fb = Factbase.new
    51.times do |i|
      fact = fb.insert
      fact.code = i + 1
      fact.keep = 0
    end
    other = fb.insert
    other.code = 51
    other.keep = 1
    error =
      assert_raises(Fbe::Error) do
        Fbe.kill_if(fb.query('(always)').each.to_a, fb:, fid: 'code') { |f| f.keep.zero? }
      end
    assert_includes(error.message, 'code = 51')
    assert_equal(52, fb.size)
    assert_equal(1, fb.query('(eq keep 1)').each.count)
  end

  def test_refuses_a_collision_even_when_another_requested_id_is_absent
    fb = Factbase.new
    2.times { fb.insert._id = 17 }
    absent = Factbase.new.insert
    absent._id = 18
    assert_raises(Fbe::Error) { Fbe.kill_if([fb.query('(always)').each.first, absent], fb:) }
    assert_equal(2, fb.size)
  end

  def test_deletes_a_few
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.hey = 4
    f.id = 555
    Fbe.kill_if([f], fb:, fid: 'id')
    assert_equal(0, fb.size)
  end

  def test_deletes_with_a_block
    fb = Factbase.new
    fb.insert.then do |f|
      f.foo = 0
      f._id = 777
    end
    fb.insert.then do |f|
      f.foo = 1
      f._id = 778
    end
    assert_equal(1, Fbe.kill_if(fb.query('(always)').each.to_a, fb:) { |f| f.foo.zero? })
    assert_equal(1, fb.size)
  end

  def test_deletes_multiple_facts
    fb = Factbase.new
    fb.insert.then { |f| f._id = 10 }
    fb.insert.then { |f| f._id = 20 }
    fb.insert.then { |f| f._id = 30 }
    facts = fb.query('(always)').each.to_a
    assert_equal(2, Fbe.kill_if([facts[0], facts[2]], fb:))
    assert_equal(1, fb.size)
  end

  def test_returns_zero_when_facts_empty
    fb = Factbase.new
    assert_equal(0, Fbe.kill_if([], fb:))
  end

  def test_returns_zero_when_block_rejects_all
    fb = Factbase.new
    fb.insert.foo = 1
    fb.insert.foo = 2
    assert_equal(0, Fbe.kill_if(fb.query('(always)').each.to_a, fb:) { false })
    assert_equal(2, fb.size)
  end

  def test_cannot_kill_nil_facts
    assert_raises(Fbe::Error, 'nil facts are not rejected with Fbe::Error') do
      Fbe.kill_if(nil, fb: Factbase.new, fid: '_id')
    end
  end

  def test_cannot_kill_nil_facts_with_a_block
    assert_raises(Fbe::Error, 'nil facts with a block are not rejected with Fbe::Error') do
      Fbe.kill_if(nil, fb: Factbase.new, fid: '_id') { true }
    end
  end

  def test_keeps_all_facts_when_facts_are_nil
    seed = Random.new_seed
    count = Random.new(seed).rand(1..16)
    fb = Factbase.new
    count.times { |i| fb.insert._id = i + 1 }
    begin
      Fbe.kill_if(nil, fb:, fid: '_id') { true }
    rescue Fbe::Error
      nil
    end
    assert_equal(count, fb.size, "facts are not kept after nil input, seed #{seed}")
  end

  def test_dont_call_block_when_facts_are_nil
    called = false
    begin
      Fbe.kill_if(nil, fb: Factbase.new, fid: '_id') { called = true }
    rescue Fbe::Error
      nil
    end
    refute(called, 'block is called for nil facts')
  end
end
