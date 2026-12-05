# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require 'webmock/minitest'
require_relative '../../lib/fbe/octo'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestOctoTraceQuota < Fbe::Test
  def test_prints_and_clears_trace_when_quota_lookup_fails
    WebMock.disable_net_connect!
    [
      Faraday::ConnectionFailed.new, Faraday::TimeoutError.new, Faraday::SSLError.new,
      Octokit::InternalServerError.new(status: 500), Octokit::Unauthorized.new(status: 401),
      Octokit::Forbidden.new(status: 403), Octokit::TooManyRequests.new(status: 429), JSON::ParserError.new
    ].each do |error|
      stub_request(:get, 'https://api.github.com/rate_limit').to_return(
        body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' }
      )
      stub_request(:get, 'https://api.github.com/user/456').to_return(
        body: '{"id":456,"login":"testuser"}', headers: { 'X-RateLimit-Remaining' => '222' }
      )
      loog = Loog::Buffer.new
      octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
      100.times { octo.user(456) }
      stub_request(:get, 'https://api.github.com/rate_limit').to_raise(error)
      octo.print_trace!(all: true)
      output = loog.to_s
      assert_includes(output, 'GitHub API trace', error.class.name)
      assert_includes(output, 'quota unknown', error.class.name)
      assert_includes(output, '/user/456: 100', error.class.name)
      octo.print_trace!(all: true)
      following = loog.to_s.delete_prefix(output)
      assert_includes(following, 'GitHub API trace is empty', error.class.name)
      refute_includes(following, '/user/456', error.class.name)
    end
  end
end
