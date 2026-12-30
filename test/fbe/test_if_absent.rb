# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require 'tmpdir'
require_relative '../../lib/fbe/if_absent'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestIfAbsent < Fbe::Test
  def test_finds_existing_values_with_backslashes
    ['tail\\', 'path\\to\\file', "slash\\'quote", 'slash\\"quote', "line\nbreak\\"].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      inserted = Fbe.if_absent(fb:) { |f| f.value = value }
      assert_equal(value, inserted.value)
      assert_nil(Fbe.if_absent(fb:) { |f| f.value = value })
      found = Fbe.if_absent(fb:, always: true) { |f| f.value = value }
      assert_equal(inserted._id, found._id)
      assert_equal(1, fb.size)
    end
  end

  def test_tells_apart_two_times_inside_one_second
    fb = Factbase.new
    early = Time.utc(2026, 9, 17, 20, 6, 10, 100_000)
    late = Time.utc(2026, 9, 17, 20, 6, 10, 900_000)
    refute_nil(
      Fbe.if_absent(fb:) do |f|
        f.what = 'thing'
        f.when = early
      end
    )
    refute_nil(
      Fbe.if_absent(fb:) do |f|
        f.what = 'thing'
        f.when = late
      end
    )
    assert_nil(
      Fbe.if_absent(fb:) do |f|
        f.what = 'thing'
        f.when = early
      end
    )
    assert_equal(2, fb.size)
  end

  def test_does_not_change_a_non_utc_time
    fb = Factbase.new
    time = Time.new(2025, 1, 1, 12, 0, 0, '+03:00')
    fb.insert.when = Time.utc(2025, 1, 1, 9)
    result = Fbe.if_absent(fb:) { |f| f.when = time }
    assert_nil(result)
    assert_equal(1, fb.size)
    assert_equal([12, 10_800], [time.hour, time.utc_offset])
  end

  def test_matches_a_frozen_non_utc_time
    fb = Factbase.new
    time = Time.new(2025, 1, 1, 12, 0, 0, '+03:00').freeze
    fb.insert.when = Time.utc(2025, 1, 1, 9)
    result = Fbe.if_absent(fb:) { |f| f.when = time }
    assert_nil(result)
    assert_equal(1, fb.size)
    assert_equal(10_800, time.utc_offset)
  end

  def test_ignores
    fb = Factbase.new
    fb.insert.foo = 'hello dude'
    n =
      Fbe.if_absent(fb:) do |f|
        f.foo = 'hello dude'
      end
    assert_nil(n)
  end

  def test_raises_on_empty_value
    assert_raises(StandardError) do
      Fbe.if_absent(fb: Factbase.new) do |f|
        f.foo = ''
      end
    end
  end

  def test_raises_on_nil
    fb = Factbase.new
    fb.insert.foo = 42
    assert_raises(StandardError) do
      Fbe.if_absent(fb: Factbase.new) do |f|
        f.foo = nil
      end
    end
  end

  def test_ignores_with_time
    fb = Factbase.new
    t = Time.now
    fb.insert.foo = t
    n =
      Fbe.if_absent(fb:) do |f|
        f.foo = t
      end
    assert_nil(n)
  end

  def test_injects
    fb = Factbase.new
    n =
      Fbe.if_absent(fb:) do |f|
        f.foo = 42
      end
    assert_equal(42, n.foo)
  end

  def test_injects_and_reads
    Fbe.if_absent(fb: Factbase.new) do |f|
      f.foo = 42
      assert_equal(42, f.foo)
    end
  end

  def test_complex_ignores
    fb = Factbase.new
    fact = fb.insert
    fact.foo = 'hello, "dude"!'
    fact.abc = 42
    t = Time.now
    fact.z = t
    fact.bar = 3.14
    n =
      Fbe.if_absent(fb:) do |f|
        f.foo = 'hello, "dude"!'
        f.abc = 42
        f.z = t
        f.bar = 3.14
      end
    assert_nil(n)
  end

  def test_ignores_system_attributes_when_matching
    fb = Factbase.new
    fb.insert.foo = 'hello dude'
    n =
      Fbe.if_absent(fb:) do |f|
        f._id = 42
        f.foo = 'hello dude'
      end
    assert_nil(n)
  end

  def test_complex_injects
    fb = Factbase.new
    fact = fb.insert
    fact.foo = 'hello, dude!'
    fact.abc = 42
    t = Time.now
    fact.z = t
    fact.bar = 3.14
    n =
      Fbe.if_absent(fb:) do |f|
        f.foo = "hello, \\\"dude\\\" \\' \\' ( \n\n ) (!   '"
        f.abc = 42
        f.z = t + 1
        f.bar = 3.15
      end
    refute_nil(n)
  end

  def test_raises_without_block
    fb = Factbase.new
    error = assert_raises(Fbe::Error) { Fbe.if_absent(fb:) }
    assert_equal('A block is required by if_absent', error.message)
    assert_equal(0, fb.size, 'if_absent inserted a fact without a block')
  end

  def test_handles_values_with_backslashes_and_quotes
    fb = Factbase.new
    inserted =
      Fbe.if_absent(fb:) do |f|
        f.title = "it\\'s a quote"
        f.comment = 'path\\to\\file'
      end
    refute_nil(inserted)
    assert_equal("it\\'s a quote", inserted.title)
    assert_equal('path\\to\\file', inserted.comment)
    assert_equal(1, fb.size)
  end

  def test_handles_escaped_double_quotes_with_backslashes
    fb = Factbase.new
    fact =
      Fbe.if_absent(fb:) do |f|
        f.tag = 'sample \"quoted\" value'
        f.count = 7
      end
    refute_nil(fact)
    assert_equal('sample \"quoted\" value', fact.tag)
    assert_equal(7, fact.count)
  end
end
