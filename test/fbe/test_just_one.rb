# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require_relative '../../lib/fbe/just_one'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestJustOne < Fbe::Test
  def test_finds_existing_values_with_backslashes
    ['tail\\', 'path\\to\\file', "slash\\'quote", 'slash\\"quote', "line\nbreak\\"].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      inserted = Fbe.just_one(fb:) { |f| f.value = value }
      assert_equal(value, inserted.value)
      found = Fbe.just_one(fb:) { |f| f.value = value }
      assert_equal(inserted._id, found._id)
      assert_equal(1, fb.size)
    end
  end

  def test_tells_apart_two_times_inside_one_second
    fb = Factbase.new
    early = Time.utc(2026, 9, 17, 20, 6, 10, 100_000)
    late = Time.utc(2026, 9, 17, 20, 6, 10, 900_000)
    Fbe.just_one(fb:) do |f|
      f.what = 'thing'
      f.when = early
    end
    Fbe.just_one(fb:) do |f|
      f.what = 'thing'
      f.when = late
    end
    assert_equal(2, fb.size)
  end

  def test_ignores
    fb = Factbase.new
    fb.insert.foo = 'hello dude'
    Fbe.just_one(fb:) do |f|
      f.foo = 'hello dude'
    end
    assert_equal(1, fb.size, 'a fact equal to an existing one was inserted')
  end

  def test_injects
    fb = Factbase.new
    n =
      Fbe.just_one(fb:) do |f|
        f.foo = 42
      end
    assert_equal(42, n.foo)
  end

  def test_ignores_system_attributes_when_matching
    seed = Random.new_seed
    fb = Factbase.new
    fb.insert.foo = 'hello dude'
    Fbe.just_one(fb:) do |f|
      f._id = Random.new(seed).rand(1..999_999)
      f.foo = 'hello dude'
    end
    assert_equal(1, fb.size, "a fact differing only in _id was inserted, seed #{seed}")
  end

  def test_ignores_version_when_matching
    seed = Random.new_seed
    fb = Factbase.new
    fb.insert.foo = 'ünï'
    Fbe.just_one(fb:) do |f|
      f._version = "#{Random.new(seed).rand(99)}.0/λ"
      f.foo = 'ünï'
    end
    assert_equal(1, fb.size, "a fact differing only in _version was inserted, seed #{seed}")
  end

  def test_raises_on_empty_value
    assert_raises(StandardError) do
      Fbe.just_one(fb: Factbase.new) do |f|
        f.foo = ''
      end
    end
  end

  def test_raises_on_nil
    assert_raises(StandardError) do
      Fbe.just_one(fb: Factbase.new) do |f|
        f.foo = nil
      end
    end
  end

  def test_raises_without_block
    assert_raises(Fbe::Error, 'just_one accepted a call without a block') do
      Fbe.just_one(fb: Factbase.new)
    end
  end

  def test_dont_insert_fact_without_block
    fb = Factbase.new
    begin
      Fbe.just_one(fb:)
    rescue Fbe::Error
      nil
    end
    assert_equal(0, fb.size, 'just_one inserted a fact without a block')
  end

  def test_handles_values_with_backslashes_and_quotes
    fb = Factbase.new
    inserted =
      Fbe.just_one(fb:) do |f|
        f.title = "it\\'s a quote"
        f.path = 'folder\\name'
      end
    refute_nil(inserted)
    assert_equal("it\\'s a quote", inserted.title)
    assert_equal('folder\\name', inserted.path)
    assert_equal(1, fb.size)
  end

  def test_handles_escaped_double_quotes_with_backslashes
    fb = Factbase.new
    fact =
      Fbe.just_one(fb:) do |f|
        f.tag = 'sample \"quoted\" value'
        f.num = 99
      end
    refute_nil(fact)
    assert_equal('sample \"quoted\" value', fact.tag)
    assert_equal(99, fact.num)
  end
end
