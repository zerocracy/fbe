# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'shellwords'
require 'yaml'
require_relative 'test__helper'

# Verifies which version the release commit stages.
class TestRelease < Fbe::Test
  def test_release_commits_the_lockfile_for_its_version
    steps = YAML.load_file(File.join(__dir__, '../.rultor.yml')).dig('release', 'script').lines.map(&:strip)
    version = steps.index { |s| s.start_with?('sed ') && s.include?('lib/fbe.rb') }
    commit = steps.index { |s| s.start_with?('git commit ') }
    staging = steps[(version + 1)...commit]
    assert_includes(staging, 'bundle exec rake')
    files = staging.grep(/\Agit add /).flat_map { |s| Shellwords.split(s).drop(2) }
    assert_includes(files, 'Gemfile.lock')
  end
end
