# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require_relative '../../lib/fbe/octo'
require_relative '../test__helper'

class TestIdenticalCommits < Fbe::Test
  def test_compares_a_revision_with_itself
    client = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    sha = '17cb6826743ec43a50406cc53a8180a4581a811d'
    comparison = client.compare('zerocracy/fbe', sha, sha)
    assert_equal('identical', comparison.status)
    assert_equal(sha, comparison.base_commit.sha)
    assert_equal(sha, comparison.merge_base_commit.sha)
    assert_equal([0, 0, 0], [comparison.ahead_by, comparison.behind_by, comparison.total_commits])
    assert_empty(comparison.commits)
    assert_empty(comparison.files)
    uppercase = client.compare('zerocracy/fbe', sha.upcase, sha)
    assert_equal('identical', uppercase.status)
    assert_equal(sha, uppercase.base_commit.sha)
    assert_equal(sha, uppercase.merge_base_commit.sha)
  end

  def test_distinguishes_release_tags
    client = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    same = client.compare('zerocracy/fbe', 'v1.0', 'v1.0')
    assert_equal('identical', same.status)
    assert_equal(same.base_commit.sha, same.merge_base_commit.sha)
    assert_empty(same.files)
    changed = client.compare('zerocracy/fbe', 'v1.0', 'v2.0')
    assert_equal('diverged', changed.status)
    assert_equal(1, changed.total_commits)
    refute_empty(changed.files)
    assert_equal('diverged', client.compare('zerocracy/fbe', 'v1.0', 'V1.0').status)
  end
end
