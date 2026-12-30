# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../../lib/fbe/copy'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestCopy < Fbe::Test
  def test_simple_copy
    fb = Factbase.new
    source = fb.insert
    source._id = 1
    source.foo = 42
    target = fb.insert
    target._id = 2
    Fbe.copy(source, target)
    assert_equal(2, target._id)
    assert_equal([2], target['_id'])
    assert_equal(42, target.foo)
    assert_equal([42], target['foo'])
  end

  def test_preserves_identity_of_fresh_target
    fb = Factbase.new
    source = fb.insert
    source._id = 1
    source._time = Time.utc(2026, 1, 1)
    source.foo = 42
    source.foo = 43
    target = fb.insert
    copied = Fbe.copy(source, target)
    assert_nil(target['_id'])
    assert_nil(target['_time'])
    assert_equal([42, 43], target['foo'])
    assert_equal([1], source['_id'])
    assert_equal(2, copied)
  end

  def test_copies_mutable_values_independently
    fb = Factbase.new
    source = fb.insert
    source.tags = +'red'
    source.tags = +'blue'
    source.created = Time.utc(2026, 5, 1)
    target = fb.insert
    Fbe.copy(source, target)
    target.tags.replace('green')
    source['tags'].last.replace('pink')
    target.created.localtime('+02:00')
    assert_equal(%w[red pink], source['tags'])
    assert_equal(%w[green blue], target['tags'])
    assert_predicate(source.created, :utc?)
  end

  def test_preserves_identity_with_custom_exceptions
    fb = Factbase.new
    source = fb.insert
    source._id = 1
    source._time = Time.utc(2026, 1, 1)
    source.foo = 42
    source.bar = 43
    target = fb.insert
    copied = Fbe.copy(source, target, except: [:foo])
    assert_nil(target['_id'])
    assert_nil(target['_time'])
    assert_nil(target['foo'])
    assert_equal([43], target['bar'])
    assert_equal(1, copied)
  end

  def test_with_except
    fb = Factbase.new
    source = fb.insert
    source._id = 1
    source.foo = 42
    target = fb.insert
    target._id = 2
    Fbe.copy(source, target, except: ['foo'])
    assert_nil(target['foo'])
  end

  def test_with_except_as_symbol
    fb = Factbase.new
    source = fb.insert
    source._id = 1
    source.foo = 42
    target = fb.insert
    target._id = 2
    Fbe.copy(source, target, except: [:foo])
    assert_nil(target['foo'])
  end
end
