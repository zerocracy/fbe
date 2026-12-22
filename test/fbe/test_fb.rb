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

  def test_rejects_what_with_bad_second_line
    seed = Random.new_seed
    junk = "BAD Ω#{Random.new(seed).rand(1_000_000)}"
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(StandardError, "the what with #{junk.inspect} on its second line is accepted, seed #{seed}") do
      fb.txn { |t| t.insert.what = "good\n#{junk}" }
    end
  end

  def test_rejects_what_with_trailing_newline
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(StandardError, 'the what with a trailing newline is accepted') do
      fb.txn { |t| t.insert.what = "issue-was-opened\n" }
    end
  end

  def test_rejects_details_with_last_line_not_ending_with_period
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(StandardError, 'the details without a final period are accepted') do
      fb.txn { |t| t.insert.details = "The first line is long and ends with a period.\nthe last one does not" }
    end
  end

  def test_accepts_details_with_short_last_line
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn { |t| t.insert.details = "Первая строка здесь достаточно длинная.\nОк." }
    assert_equal(1, fb.query('(exists details)').each.to_a.size, 'the details with a short last line are rejected')
  end

  def test_accepts_details_with_first_line_not_ending_with_period
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    fb.txn { |t| t.insert.details = "The first sentence is long enough here\nand it goes on in the second line." }
    assert_equal(1, fb.query('(exists details)').each.to_a.size, 'the details broken over two lines are rejected')
  end

  def test_rejects_short_details_broken_over_lines
    fb = Fbe.fb(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_raises(StandardError, 'the short details broken over two lines are accepted') do
      fb.txn { |t| t.insert.details = "Ok.\nÜbel." }
    end
  end
end
