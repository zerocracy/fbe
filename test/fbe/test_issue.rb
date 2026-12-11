# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/issue'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestIssue < Fbe::Test
  def test_simple
    fb = Factbase.new
    f = fb.insert
    f.repository = 323
    f.issue = 333
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    assert_equal('yegor256/test#333', Fbe.issue(f, global:, options:, loog: Loog::NULL))
  end

  def test_with_float_ids
    fb = Factbase.new
    f = fb.insert
    f.repository = 323.0
    f.issue = 333.0
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    assert_equal('yegor256/test#333', Fbe.issue(f, global:, options:, loog: Loog::NULL))
  end

  def test_with_non_numeric_repository
    fb = Factbase.new
    f = fb.insert
    f.repository = 'yegor'
    f.issue = 333
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    assert_raises(Fbe::Error) { Fbe.issue(f, global:, options:, loog: Loog::NULL) }
  end

  def test_with_infinite_repository
    [Float::INFINITY, -Float::INFINITY, Float::NAN].each do |bad|
      fb = Factbase.new
      f = fb.insert
      f.repository = bad
      f.issue = 333
      assert_raises(Fbe::Error) do
        Fbe.issue(f, global: {}, options: Judges::Options.new({ 'testing' => true }), loog: Loog::NULL)
      end
    end
  end

  def test_with_infinite_issue
    [Float::INFINITY, -Float::INFINITY, Float::NAN].each do |bad|
      fb = Factbase.new
      f = fb.insert
      f.repository = 549_866_411
      f.issue = bad
      assert_raises(Fbe::Error) do
        Fbe.issue(f, global: {}, options: Judges::Options.new({ 'testing' => true }), loog: Loog::NULL)
      end
    end
  end

  def test_with_missing_properties
    fb = Factbase.new
    f = fb.insert
    options = Judges::Options.new({ 'testing' => true })
    assert_raises(Fbe::Error) { Fbe.issue(f, global: {}, options:, loog: Loog::NULL) }
    f.repository = 549_866_411
    assert_raises(Fbe::Error) { Fbe.issue(f, global: {}, options:, loog: Loog::NULL) }
    f.issue = 'abc'
    assert_raises(Fbe::Error) { Fbe.issue(f, global: {}, options:, loog: Loog::NULL) }
  end
end
