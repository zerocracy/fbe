# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe'
require_relative '../../lib/fbe/fb'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestFb < Fbe::Test
  def test_promises_no_unique_id_it_can_not_check
    assert_nil(
      File.read(File.join(__dir__, '../../rules/basic.fe'))[/\(unique _id\)/],
      'A rule sees one fact at a time, so it must not promise that an _id is unique'
    )
  end

  def test_simple
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::Buffer.new
    Fbe.fb.insert.foo = 1
    Fbe.fb.insert.bar = 2
    assert_equal(1, Fbe.fb.query('(exists bar)').each.to_a.size)
    stdout = $loog.to_s
    assert_includes(stdout, 'Inserted new fact #1', stdout)
  end

  def test_takes_the_timeout_of_the_judge
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new({ 'timeout' => 7 }), loog: Loog::NULL)
    assert_kind_of(Factbase::Impatient, fb)
    assert_in_delta(7.0, fb.instance_variable_get(:@timeout))
  end

  def test_refuses_another_fb_for_the_same_global
    opts = Judges::Options.new
    global = {}
    first = Factbase.new
    decorated = Fbe.fb(fb: first, global:, options: opts, loog: Loog::NULL)
    assert_same(decorated, Fbe.fb(fb: first, global:, options: opts, loog: Loog::NULL))
    assert_same(decorated, Fbe.fb(fb: decorated, global:, options: opts, loog: Loog::NULL))
    assert_raises(Fbe::Error) { Fbe.fb(fb: Factbase.new, global:, options: opts, loog: Loog::NULL) }
    global.delete(:fb)
    second = Factbase.new
    Fbe.fb(fb: second, global:, options: opts, loog: Loog::NULL).insert.foo = 1
    assert_equal(1, Fbe.fb(fb: second, global:, options: opts, loog: Loog::NULL).size)
    assert_equal(0, first.size)
  end

  def test_defends_against_improper_facts
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::Buffer.new
    assert_raises(StandardError, 'issue without repository') do
      Fbe.fb.txn do |fbt|
        f = fbt.insert
        f.what = 'issue-was-opened'
        f.issue = 42
        f.where = 'github'
      end
    end
    assert_raises(StandardError, 'repository without where') do
      Fbe.fb.txn do |fbt|
        f = fbt.insert
        f.what = 'issue-was-opened'
        f.repository = 44
      end
    end
  end

  def test_rejects_multiline_what
    ["good\nBAD WHAT", "BAD WHAT\ngood", "good\ngood", "good\n"].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      assert_raises(StandardError, value.inspect) { fb.insert.what = value }
    end
  end

  def test_accepts_valid_what
    %w[good issue-was-opened].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      fact = fb.insert
      fact.what = value
      assert_equal(value, fact.what)
    end
  end

  def test_accepts_valid_multiline_details
    [
      "The first sentence is long enough here.\nOk.",
      "The first sentence is long enough here\nand it goes on in the second line.",
      "#{'a' * 11}\n#{'b' * 12}.",
      "#{'a' * 24}."
    ].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      fact = fb.insert
      fact.details = value
      assert_equal(value, fact.details)
    end
  end

  def test_rejects_invalid_details
    [
      '',
      "#{'a' * 23}.",
      "#{'a' * 11}\n#{'b' * 11}.",
      'The description is long enough but has no period',
      'The description has  two spaces and a period.',
      "The first sentence is long enough here.\nNo final period",
      "The first sentence is long enough here.\n"
    ].each do |value|
      fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
      assert_raises(StandardError, value.inspect) { fb.insert.details = value }
    end
  end

  def test_defends_against_duplicates
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::Buffer.new
    assert_raises(StandardError) do
      Fbe.fb.insert.then do |f|
        f._id = 42
        f._id = 43
      end
    end
  end

  def test_sets_job
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new(job_id: 42)
    $loog = Loog::Buffer.new
    f = Fbe.fb.insert
    f.what = 'hello'
    f = Fbe.fb.query('(eq what "hello")').each.first
    assert_equal([42], f['_job'])
  end

  def test_increment_id_in_transaction
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::Buffer.new
    Fbe.fb.txn do |fbt|
      fbt.insert
      fbt.insert
    end
    arr = Fbe.fb.query('(always)').each.to_a
    assert_equal(1, arr[0]._id)
    assert_equal(2, arr[1]._id)
  end

  def test_adds_meta_properties
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new('JOB_ID' => 42)
    $loog = Loog::Buffer.new
    Fbe.fb.insert
    f = Fbe.fb.query('(always)').each.first
    refute_nil(f._id)
    refute_nil(f._time)
    refute_nil(f._version)
    refute_nil(f._job)
  end

  def test_dont_reuse_id_of_deleted_fact
    seed = Random.new_seed
    count = Random.new(seed).rand(2..16)
    fbx = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    count.times { |i| fbx.insert.foo = i }
    fbx.query("(eq _id #{count})").delete!
    f = fbx.insert
    f.foo = 'ünïque'
    assert_equal(count + 1, f._id, "id of a deleted fact is given out again, seed #{seed}")
  end

  def test_dont_reuse_ids_when_every_fact_is_deleted
    seed = Random.new_seed
    count = Random.new(seed).rand(1..16)
    fbx = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    count.times { |i| fbx.insert.foo = i }
    fbx.query('(always)').delete!
    f = fbx.insert
    f.foo = 'ünïque'
    assert_equal(count + 1, f._id, "numbering starts over after deleting every fact, seed #{seed}")
  end

  def test_numbers_after_highest_id_of_origin
    seed = Random.new_seed
    id = Random.new(seed).rand(1..1_000_000)
    fb = Factbase.new
    fb.insert._id = id
    fbx = Fbe.fb(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    f = fbx.insert
    f.foo = 'ünïque'
    assert_equal(id + 1, f._id, "new fact does not follow the highest id of the origin, seed #{seed}")
  end

  def test_dont_reuse_id_of_fact_deleted_in_the_same_transaction
    seed = Random.new_seed
    count = Random.new(seed).rand(1..16)
    fbx = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    count.times { |i| fbx.insert.foo = i }
    fbx.txn do |fbt|
      fbt.query("(eq _id #{count})").delete!
      fbt.insert.foo = 'ünïque'
    end
    assert_equal(
      [count + 1], fbx.query("(eq foo 'ünïque')").each.first['_id'],
      "id is given out twice in a transaction, seed #{seed}"
    )
  end
end
