# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/delete'
require_relative '../../lib/fbe/fb'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestDelete < Fbe::Test
  def test_deletes_one_property
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.hey = 4
    f._id = 555
    Fbe.delete(f, 'foo', 'bar', fb:)
    assert_equal(1, fb.size)
    assert_equal(1, fb.query('(exists hey)').each.to_a.size)
    assert_equal(4, fb.query('(exists hey)').each.first.hey)
  end

  def test_deletes_property_given_as_symbol
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.hey = 4
    f._id = 555
    Fbe.delete(f, :foo, fb:)
    assert_equal(0, fb.query('(exists foo)').each.to_a.size)
    assert_equal(1, fb.query('(exists hey)').each.to_a.size)
  end

  def test_deletes_that_is_absent
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f._id = 555
    Fbe.delete(f, 'bar', fb:)
    assert_equal(1, fb.size)
  end

  def test_leaves_the_fact_in_its_place_when_property_is_absent
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f._id = 555
    fb.insert._id = 556
    Fbe.delete(f, 'bar', fb:)
    assert_equal([555, 556], fb.query('(always)').each.map(&:_id), 'the fact was deleted and inserted again')
  end

  def test_refuses_idless_fact_when_property_is_absent
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    error = assert_raises(Fbe::Error) { Fbe.delete(f, 'bar', fb:) }
    assert_equal('There is no "_id" in the fact', error.message)
  end

  def test_deletes_when_many
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.foo = 'hello'
    f.bar = 4
    f._id = 555
    Fbe.delete(f, 'bar', fb:)
    assert_equal(1, fb.size)
    assert_equal([42, 'hello'], fb.query('(exists foo)').each.first['foo'])
  end

  def test_deletes_nothing
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.foo = 'hello'
    f._id = 555
    Fbe.delete(f, 'bar', fb:)
    assert_equal(1, fb.size)
    assert_equal([42, 'hello'], fb.query('(exists foo)').each.first['foo'])
  end

  def test_deletes_two_properties
    fb = Factbase.new
    f = fb.insert
    f.foo = 42
    f.hey = 4
    f._id = 555
    Fbe.delete(f, 'foo', 'hey', fb:)
    assert_equal(1, fb.size)
    assert_equal(0, fb.query('(exists hey)').each.to_a.size)
  end

  def test_deletes_safely
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new(job_id: 42)
    $loog = Loog::Buffer.new
    f = Fbe.fb.insert
    f.foo = 'hello'
    Fbe.delete(f, 'foo')
    fact = Fbe.fb.query('(always)').each.first
    assert_equal([1], fact['_id'])
    assert_equal([42], fact['_job'])
  end

  def test_deletes_id
    fb = Factbase.new
    f = fb.insert
    f._id = 44
    Fbe.delete(f, '_id', fb:)
    fact = fb.query('(always)').each.first
    assert_nil(fact['_id'])
    assert_empty(fact.all_properties)
  end

  def test_deletes_in_transaction
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new(job_id: 42)
    $loog = Loog::Buffer.new
    Fbe.fb.txn do |fbt|
      fbt.insert.then do |f|
        f.issue = 444
        f.where = 'github'
        f.repository = 555
        f.who = 887
        f.when = Time.now
        f.foo = 1
      end
    end
    before = Fbe.fb.query('(always)').each.first
    Fbe.delete(before, 'foo')
    after = Fbe.fb.query('(always)').each.first
    assert_nil(after['foo'])
  end

  def test_deletes_when_duplicate_id
    fb = Factbase.new
    f = fb.insert
    f._id = 44
    f._id = 45
    Fbe.delete(f, '_id', fb:)
    fact = fb.query('(always)').each.first
    assert_nil(fact['_id'])
  end

  def test_rejects_duplicate_fact_ids
    fb = Factbase.new
    first = fb.insert
    first._id = 44
    first.foo = 'first'
    second = fb.insert
    second._id = 44
    second.foo = 'second'
    error = assert_raises(Fbe::Error) { Fbe.delete(first, 'foo', fb:) }
    assert_equal('2 facts share _id = 44, cannot delete one of them', error.message)
    assert_equal(2, fb.size)
  end

  def test_preserves_system_props_on_decorated_fb
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '3' } }
    )
    fb = Factbase.new
    global = {}
    options = Judges::Options.new(job_id: 42)
    loog = Loog::NULL
    fbx = Fbe.fb(fb:, global:, options:, loog:)
    fbx.insert.then { |f| f.foo = 1 }
    fbx.insert.then { |f| f.foo = 2 }
    target = fbx.query('(eq foo 1)').each.first
    snapshot = { id: target._id, time: target._time, version: target._version, job: target._job }
    target.bar = 'temp'
    Fbe.delete(target, 'bar', fb: fbx)
    after = fbx.query('(eq foo 1)').each.first
    assert_equal(snapshot[:id], after._id)
    assert_equal(snapshot[:time], after._time)
    assert_equal(snapshot[:version], after._version)
    assert_equal(snapshot[:job], after._job)
  end

  def test_deletes_present_property_listed_after_absent_one
    fb = Factbase.new
    f = fb.insert
    f._id = 1
    f.foo = 1
    f.bar = 2
    Fbe.delete(f, 'absent', 'bar', fb:)
    after = fb.query('(eq _id 1)').each.first
    assert_nil(after['bar'], 'the present property was not deleted')
    assert_equal([1], after['foo'], 'the other property was lost')
  end

  def test_deletes_present_property_listed_before_absent_one
    fb = Factbase.new
    f = fb.insert
    f._id = 1
    f.foo = 1
    f.bar = 2
    Fbe.delete(f, 'foo', 'absent', fb:)
    after = fb.query('(eq _id 1)').each.first
    assert_nil(after['foo'], 'the present property was not deleted')
    assert_equal([2], after['bar'], 'the other property was lost')
  end

  def test_keeps_fact_when_all_listed_properties_are_absent
    fb = Factbase.new
    f = fb.insert
    f._id = 1
    f.foo = 1
    Fbe.delete(f, 'absent', 'missing', fb:)
    assert_equal([1], fb.query('(eq _id 1)').each.first['foo'], 'the fact was changed')
    assert_equal(1, fb.size, 'the fact count changed')
  end

  def test_deletes_with_string_id_containing_spaces_and_quotes
    fb = Factbase.new
    f = fb.insert
    key = "a \"b\" 'c' \\ d\\"
    f.key = key
    f.foo = 1
    f.bar = 2
    Fbe.delete(f, 'bar', fb:, id: 'key')
    after = fb.query(Factbase::Term.new(:eq, [:key, key])).each.first
    refute_nil(after)
    assert_nil(after['bar'])
    assert_equal([1], after['foo'])
  end

  def test_deletes_with_time_id
    fb = Factbase.new
    f = fb.insert
    at = Time.parse('2026-01-02 03:04:05 UTC')
    f.at = at
    f.foo = 1
    f.bar = 2
    Fbe.delete(f, 'foo', fb:, id: 'at')
    after = fb.query(Factbase::Term.new(:eq, [:at, at])).each.first
    refute_nil(after)
    assert_nil(after['foo'])
    assert_equal([2], after['bar'])
  end
end
