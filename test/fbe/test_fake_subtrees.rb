# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/fbe'
require_relative '../../lib/fbe/fake_octokit'
require_relative '../test__helper'

class TestFakeSubtrees < Fbe::Test
  def test_walks_two_directory_entries_by_sha
    client = Fbe::FakeOctokit.new
    repo = 'example/project'
    root = client.tree(repo, 'master')
    github = root[:tree].find { |entry| entry[:path] == '.github' }
    child = client.tree(repo, github[:sha])
    assert_equal(github[:sha], child[:sha])
    assert_equal(['workflows'], child[:tree].map { |entry| entry[:path] })
    workflows = client.tree(repo, child[:tree].first[:sha])
    assert_equal(child[:tree].first[:sha], workflows[:sha])
    assert_equal(%w[actionlint.yml copyrights.yml zerocracy.yml], workflows[:tree].map { |entry| entry[:path] })
    assert_equal(
      ['workflows'] + workflows[:tree].map { |entry| "workflows/#{entry[:path]}" },
      client.tree(repo, github[:sha], recursive: true)[:tree].map { |entry| entry[:path] }
    )
  end
end
