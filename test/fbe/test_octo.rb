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
class TestOcto < Fbe::Test
  def test_fake_repository_gives_each_owner_its_id
    o = Fbe::FakeOctokit.new
    assert_equal(24_234_201, o.repository('zerocracy/fbe')[:owner][:id], 'zerocracy has its own id')
    assert_equal(526_301, o.repository('yegor256/judges')[:owner][:id], 'yegor256 keeps his id')
  end

  def test_simple_use
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    o = Fbe.octo(loog: Loog::NULL, global:, options:)
    refute_predicate(o, :off_quota?)
    refute_nil(o.pull_request('foo/foo', 42))
    refute_nil(o.commit_pulls('foo/foo', 'sha'))
  end

  def test_gives_different_ids_to_names_with_the_same_letters
    o = Fbe::FakeOctokit.new
    refute_equal(o.name_to_number('zerocracy/fbe'), o.name_to_number('zerocracy/feb'))
    refute_equal(o.repository('zerocracy/fbe')[:id], o.repository('zerocracy/feb')[:id])
  end

  def test_post_comment
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    o = Fbe.octo(loog: Loog::NULL, global:, options:)
    assert_equal(42, o.add_comment('foo/foo', 4, 'hello!')[:id])
  end

  def test_give_repo_a_star
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    o = Fbe.octo(loog: Loog::NULL, global:, options:)
    assert(o.star('foo/foo'))
  end

  def test_detect_bot
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    o = Fbe.octo(loog: Loog::NULL, global:, options:)
    assert_equal('Bot', o.user(29_139_614)[:type])
    assert_equal('User', o.user('yegor256')[:type])
    assert_equal('User', o.user(42)[:type])
  end

  def test_fake_events_have_one_repo_shape
    events = Fbe::FakeOctokit.new.repository_events('yegor256/judges')
    events.each do |e|
      assert_kind_of(String, e[:id], e.inspect)
      assert_equal(Fbe::FakeOctokit.new.name_to_number('yegor256/judges'), e[:repo][:id], e.inspect)
      assert_equal('yegor256/judges', e[:repo][:name], e.inspect)
    end
  end

  def test_fake_events_grow_older_as_ids_shrink
    seed = Random.new_seed
    repo = "яндекс/тест-#{Random.new(seed).rand(1_000_000)}"
    events = Fbe::FakeOctokit.new.repository_events(repo, {}).sort_by { Integer(_1[:id], 10) }
    times = events.map { _1[:created_at] }
    assert_equal(times.sort, times, "timestamps of #{repo} do not follow the ids (seed: #{seed})")
  end

  def test_fake_events_dont_share_timestamps
    seed = Random.new_seed
    repo = "zerocracy/#{'ж' * Random.new(seed).rand(1..100)}"
    times = Fbe::FakeOctokit.new.repository_events(repo, {}).map { _1[:created_at] }
    assert_equal(times.uniq, times, "two events of #{repo} share a timestamp (seed: #{seed})")
  end

  def test_fake_events_dont_happen_in_future
    seed = Random.new_seed
    repo = "#{Random.new(seed).rand(1_000_000)}/ünïcødé"
    times = Fbe::FakeOctokit.new.repository_events(repo, {}).map { _1[:created_at] }
    assert_operator(Time.now, :>=, times.max, "an event of #{repo} is dated in the future (seed: #{seed})")
  end

  def test_fake_events_grow_older_as_ids_shrink_through_octo
    seed = Random.new_seed
    repo = "yegor256/#{'щ' * Random.new(seed).rand(1..80)}"
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    times = o.repository_events(repo, {}).sort_by { Integer(_1[:id], 10) }.map { _1[:created_at] }
    assert_equal(times.sort, times, "timestamps of #{repo} from octo do not follow the ids (seed: #{seed})")
  end

  def test_rate_limit
    o = Fbe::FakeOctokit.new
    assert_equal(100, o.rate_limit.remaining)
  end

  def test_reads_nickname_by_id
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      body: { login: 'Dude56' }.to_json, headers: { 'Content-Type': 'application/json' }
    )
    nick = o.user_name_by_id(42)
    assert_equal('dude56', nick)
  end

  def test_user_name_by_id_raises_on_forbidden
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      status: 403, body: '{}', headers: { 'Content-Type' => 'application/json' }
    )
    assert_raises(Fbe::Error) { o.user_name_by_id(42) }
  end

  def test_repo_id_by_name_raises_on_forbidden
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(
      status: 403, body: '{}', headers: { 'Content-Type' => 'application/json' }
    )
    assert_raises(Fbe::Error) { o.repo_id_by_name('foo/bar') }
  end

  def test_user_name_by_id_raises_on_not_found
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      status: 404, body: '{}', headers: { 'Content-Type' => 'application/json' }
    )
    assert_raises(Fbe::Error) { o.user_name_by_id(42) }
  end

  def test_repo_id_by_name_raises_on_not_found
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repos/acme/absent').to_return(
      status: 404, body: '{}', headers: { 'Content-Type' => 'application/json' }
    )
    assert_raises(Fbe::Error) { o.repo_id_by_name('acme/absent') }
  end

  def test_repo_name_by_id_raises_on_not_found
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repositories/999999').to_return(
      status: 404, body: '{}', headers: { 'Content-Type' => 'application/json' }
    )
    assert_raises(Fbe::Error) { o.repo_name_by_id(999_999) }
  end

  def test_reads_repo_id_by_name
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(
      body: { id: 42 }.to_json, headers: { 'Content-Type': 'application/json' }
    )
    id = o.repo_id_by_name('foo/bar')
    assert_equal(42, id)
  end

  def test_reads_lost_repo_id_by_name
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(status: 404)
    assert_raises(StandardError) { o.repo_id_by_name('foo/bar') }
  end

  def test_fails_user_request_when_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '3' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_raises(StandardError) { o.user(42) }
  end

  def test_rate_limit_bang_works_when_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 7 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '7' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => 'fake-token' }))
    assert_predicate(o, :off_quota?)
    assert_equal(7, o.rate_limit!.remaining)
    assert_raises(Fbe::OffQuota) { o.user(42) }
    assert_not_requested(:get, 'https://api.github.com/user/42')
  end

  def test_raw_rate_limit_works_when_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 7 }, resources: { search: { remaining: 30 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '7' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => 'fake-token' }))
    assert_predicate(o, :off_quota?)
    %w[/rate_limit rate_limit].each do |path|
      assert_equal(30, o.get(path).dig(:resources, :search, :remaining))
    end
    assert_predicate(o, :off_quota?)
  end

  def test_unrelated_raw_gets_remain_blocked_when_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 7 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '7' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => 'fake-token' }))
    %w[/user/42 /repos/foo/rate_limit https://example.com/rate_limit].each do |path|
      assert_raises(Fbe::OffQuota) { o.get(path) }
    end
  end

  def test_no_failure_on_printing_when_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '3' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    o.print_trace!
  end

  def test_reads_repo_name_by_id
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    global = {}
    o = Fbe.octo(loog: Loog::NULL, global:, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repositories/42').to_return(
      body: { full_name: 'Foo/bar56-Ff' }.to_json, headers: { 'Content-Type': 'application/json' }
    )
    nick = o.repo_name_by_id(42)
    assert_equal('foo/bar56-ff', nick)
  end

  def test_caching
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    global = {}
    o = Fbe.octo(loog: Loog::NULL, global:, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/users/yegor256')
      .to_return(
        body: '{}',
        headers: { 'Cache-Control' => 'public, max-age=60', 'etag' => 'abc', 'x-ratelimit-remaining' => '10000' }
      )
      .times(1)
      .then
      .to_raise(Fbe::Error, 'second request should be cached, not passed to GitHub API!')
    o.user('yegor256')
    o.user('yegor256')
  end

  def test_rate_limit_remaining
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      body: '', headers: { 'X-RateLimit-Remaining' => '4' }
    )
    o = Octokit::Client.new
    assert_equal(222, o.rate_limit.remaining)
    o.user(42)
    assert_equal(4, o.rate_limit.remaining)
    assert_equal(4, o.rate_limit.remaining)
  end

  def test_off_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":50}}', headers: { 'X-RateLimit-Remaining' => '50' } }
    )
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      body: '', headers: { 'X-RateLimit-Remaining' => '49' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute_predicate(o, :off_quota?)
    o.user(42)
    assert_predicate(o, :off_quota?)
  end

  def test_off_quota_when_probe_is_forbidden
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      status: 403, body: '{"message":"You have exceeded a secondary rate limit"}',
      headers: { 'Content-Type' => 'application/json' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_predicate(o, :off_quota?)
  end

  def test_off_quota_twice
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":51}}', headers: { 'X-RateLimit-Remaining' => '51' } }
    )
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      { body: '', headers: { 'X-RateLimit-Remaining' => '5555' } },
      { body: '', headers: { 'X-RateLimit-Remaining' => '5' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute_predicate(o, :off_quota?)
    o.user(42)
    refute_predicate(o, :off_quota?)
    o.user(42)
    assert_predicate(o, :off_quota?)
  end

  def test_off_quota_search_when_search_resource_exhausted
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 1 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute_predicate(o, :off_quota?, 'core quota is healthy, off_quota? must stay false')
    assert(
      o.off_quota?(resource: :search),
      'search quota is below threshold, off_quota?(resource: :search) must be true'
    )
  end

  def test_off_quota_search_uses_middleware_count_when_last_response_loses_search_resource
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 5 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    stub_request(:get, %r{https://api.github.com/search/issues}).to_return(
      body: { total_count: 0, incomplete_results: false, items: [] }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_equal(0, o.search_issues('repo:foo/bar type:issue')[:total_count])
    client = o.instance_variable_get(:@origin)
    client.define_singleton_method(:rate_limit!) do
      result = @origin.rate_limit!
      @lost = Struct.new(:body).new({ 'rate' => { 'remaining' => result.remaining } })
      result
    end
    client.define_singleton_method(:last_response) do
      @lost || @origin.last_response
    end
    assert(
      o.off_quota?(resource: :search),
      'search quota check must use middleware remaining after a search request ' \
      'even when last_response loses resources.search'
    )
  end

  def test_search_issues_blocked_when_search_quota_exhausted
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 1 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_raises(Fbe::OffQuota) { o.search_issues('repo:foo/bar type:issue') }
  end

  def test_search_issues_allowed_when_search_quota_ok_but_core_low
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 1 }, resources: { core: { remaining: 1 }, search: { remaining: 30 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '1' }
    )
    stub_request(:get, %r{https://api.github.com/search/issues}).to_return(
      body: { total_count: 0, incomplete_results: false, items: [] }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_raises(Fbe::OffQuota) { o.user(42) }
    result = o.search_issues('repo:foo/bar type:issue')
    assert_equal(0, result[:total_count])
  end

  def test_off_quota_search_falls_back_to_core_when_no_search_resource
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute(
      o.off_quota?(resource: :search),
      'when payload lacks resources.search, off_quota? must fall back to the core remaining count'
    )
  end

  def test_off_quota_search_uses_default_threshold_of_five
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 5 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute(o.off_quota?(resource: :search), 'remaining=5 must NOT trip the default search threshold of 5 (strict <)')
    assert(
      o.off_quota?(resource: :search, threshold: 6),
      'remaining=5 with explicit threshold=6 must trip off_quota?'
    )
  end

  def test_off_quota_core_uses_default_threshold_of_fifty
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 49 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '49' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_predicate(o, :off_quota?, 'remaining=49 must trip the default core threshold of 50')
  end

  def test_off_quota_when_quota_probe_fails_with_server_error
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(status: 500, body: '{"message":"boom ü"}')
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert(
      o.off_quota?(threshold: 50, resource: :core),
      'a 500 from the rate_limit probe is not reported as off-quota'
    )
  end

  def test_off_quota_when_quota_probe_is_unauthorized
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(status: 401, body: '{"message":"bad token"}')
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert(
      o.off_quota?(threshold: 50, resource: :core),
      'a 401 from the rate_limit probe is not reported as off-quota'
    )
  end

  def test_off_quota_when_quota_probe_times_out
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_raise(Faraday::TimeoutError.new('execution expired'))
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert(
      o.off_quota?(threshold: 50, resource: :core),
      'a timeout of the rate_limit probe is not reported as off-quota'
    )
  end

  def test_off_quota_search_when_quota_probe_cannot_connect
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_raise(Faraday::ConnectionFailed.new('socket is closed'))
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert(
      o.off_quota?(threshold: 5, resource: :search),
      'a broken connection in the search-quota probe is not reported as off-quota'
    )
  end

  def test_fails_user_request_when_quota_probe_fails
    WebMock.disable_net_connect!
    seed = Random.new_seed
    id = Random.new(seed).rand(1..100_000)
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(status: 502, body: '{"message":"gateway"}')
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert_raises(Fbe::OffQuota, "user request with a broken quota probe does not pause the cycle (seed: #{seed})") do
      o.user(id)
    end
  end

  def test_off_quota_search_when_last_response_is_nil
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    refute(
      o.off_quota?(resource: :search),
      'with no prior request made, last_response is nil and we must fall back to core quota'
    )
  end

  def test_search_methods_are_routed_through_search_quota_check
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 1 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    Fbe::SEARCH_METHODS.each do |m|
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
      assert_raises(Fbe::OffQuota, "search method #{m} must be blocked when search quota is exhausted") do
        o.__send__(m, 'q')
      end
    end
  end

  def test_send_routes_through_quota_guard
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 1 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    Fbe::SEARCH_METHODS.each do |m|
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
      assert_raises(Fbe::OffQuota, "send(:#{m}) must be blocked when search quota is exhausted") do
        o.send(m, 'q') # rubocop:disable Style/Send
      end
    end
  end

  def test_public_send_routes_through_quota_guard
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: { rate: { remaining: 4_999 }, resources: { core: { remaining: 4_999 }, search: { remaining: 1 } } }.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
    )
    Fbe::SEARCH_METHODS.each do |m|
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
      assert_raises(Fbe::OffQuota, "public_send(:#{m}) must be blocked when search quota is exhausted") do
        o.public_send(m, 'q')
      end
    end
  end

  def test_send_routes_core_methods_through_quota_guard
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '3' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_raises(Fbe::OffQuota, 'send(:user) must be blocked when core quota is exhausted') do
      o.send(:user, 42) # rubocop:disable Style/Send
    end
    assert_raises(Fbe::OffQuota, 'public_send(:user) must be blocked when core quota is exhausted') do
      o.public_send(:user, 42) # rubocop:disable Style/SendWithLiteralMethodName
    end
  end

  def test_print_quota_left_while_initialize
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '1234' }
    )
    buf = Loog::Buffer.new
    Fbe.octo(loog: buf, global: {}, options: Judges::Options.new({ 'github_token' => 'secret_github_token' }))
    assert_match(/Accessing GitHub API with a token \(19 chars, ending by "oken", 1234 quota remaining\)/, buf.to_s)
  end

  def test_builds_client_when_quota_probe_fails
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      status: 403, body: '{"message":"You have exceeded a secondary rate limit"}',
      headers: { 'Content-Type' => 'application/json' }
    )
    buf = Loog::Buffer.new
    Fbe.octo(loog: buf, global: {}, options: Judges::Options.new({ 'github_token' => 'secret_github_token' }))
    assert_match(/quota unknown/, buf.to_s)
  end

  def test_retrying
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    global = {}
    o = Fbe.octo(loog: Loog::NULL, global:, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/users/yegor256')
      .to_raise(Octokit::TooManyRequests.new)
      .times(1)
      .then
      .to_return(body: '{}')
    o.user('yegor256')
  end

  def test_retrying_on_error_response
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    global = {}
    o = Fbe.octo(loog: Loog::NULL, global:, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/users/yegor256')
      .to_return(status: 503)
      .times(1)
      .then
      .to_return(body: '{}')
    o.user('yegor256')
  end

  def test_sends_the_token_from_the_option
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub = stub_request(:get, 'https://api.github.com/repositories/42')
      .with(headers: { 'Authorization' => 'token secret-of-option' })
      .to_return(body: '{}', headers: { 'Content-Type' => 'application/json' })
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_token' => 'secret-of-option' }))
    o.repository(42)
    assert_requested(stub)
  end

  def test_sends_the_token_from_the_environment
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub = stub_request(:get, 'https://api.github.com/repositories/42')
      .with(headers: { 'Authorization' => 'token secret-of-env' })
      .to_return(body: '{}', headers: { 'Content-Type' => 'application/json' })
    before = ENV.fetch('GITHUB_TOKEN', nil)
    ENV['GITHUB_TOKEN'] = 'secret-of-env'
    begin
      Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new).repository(42)
    ensure
      ENV['GITHUB_TOKEN'] = before
    end
    assert_requested(stub)
  end

  def test_retrying_on_server_errors
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    [500, 502, 503].each do |code|
      stub_request(:get, "https://api.github.com/repositories/#{code}")
        .to_return(status: code)
        .times(1)
        .then
        .to_return(body: '{}', headers: { 'Content-Type' => 'application/json' })
      o.repository(code)
    end
  end

  def test_retries_a_failed_get_four_times
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    ok = stub_request(:get, 'https://api.github.com/repositories/77')
      .to_return(status: 503).times(4)
      .then.to_return(body: '{}', headers: { 'Content-Type' => 'application/json' })
    o.repository(77)
    assert_requested(ok, times: 5)
    bad = stub_request(:get, 'https://api.github.com/repositories/78').to_return(status: 503)
    assert_raises(Octokit::ServiceUnavailable) { o.repository(78) }
    assert_requested(bad, times: 5)
  end

  def test_retrying_on_too_many_requests
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repositories/429')
      .to_return(status: 429)
      .times(1)
      .then
      .to_return(body: '{}', headers: { 'Content-Type' => 'application/json' })
    o.repository(429)
  end

  def test_not_retrying_on_not_found
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    stub_request(:get, 'https://api.github.com/repositories/404').to_return(status: 404)
    assert_raises(Octokit::NotFound) { o.repository(404) }
    assert_requested(:get, 'https://api.github.com/repositories/404', times: 1)
  end

  def test_with_broken_token
    skip("it's a live test, run it manually if you need it")
    WebMock.enable_net_connect!
    global = {}
    options = Judges::Options.new({ 'github_token' => 'incorrect-value' })
    o = Fbe.octo(loog: Loog::NULL, global:, options:)
    assert_raises(StandardError) { o.repository('zerocracy/fbe') }
  end

  def test_workflow_run_usage
    WebMock.disable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal(53_000, o.workflow_run_usage('zerocracy/fbe', 1)[:run_duration_ms])
  end

  def test_commit_pulls
    skip("it's a live test, run it manually if you need it")
    WebMock.enable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new)
    assert_equal(1, o.commit_pulls('zerocracy/fbe', '0b7d0699bd744b62c0731064c2adaad0c58e1416').size)
    assert_equal(0, o.commit_pulls('zerocracy/fbe', '16b3ea6b71c6e932ba7666c40ca846ecaa6d6f0d').size)
  end

  def test_search_issues
    WebMock.disable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal(42, o.search_issues('repo:zerocracy/fbe type:issue').dig(:items, 0, :number))
    total = 2
    assert_equal(total, o.search_issues('repo:zerocracy/fbe type:pr')[:total_count])
    assert_equal(total, o.search_issues('repo:zerocracy/fbe type:pr')[:items].count)
    unmerged = 1
    assert_equal(unmerged, o.search_issues('repo:zerocracy/fbe type:pr is:unmerged')[:total_count])
    assert_equal(unmerged, o.search_issues('repo:zerocracy/fbe type:pr is:unmerged')[:items].count)
  end

  def test_pauses_when_quota_is_exceeded
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } },
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '1' } },
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '10000' } }
    )
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'github_api_pause' => 0.01 }))
    stub_request(:get, 'https://api.github.com/users/foo')
      .to_return(
        body: '{}',
        headers: { 'x-ratelimit-remaining' => '1' }
      )
      .to_return(
        body: '{}',
        headers: { 'x-ratelimit-remaining' => '10000' }
      )
    o.user('foo')
    assert_predicate(o, :off_quota?)
  end

  def test_fetches_fake_check_runs_for_ref
    WebMock.disable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    sha = 'f2ca1bb6c7e907d06'
    result = o.check_runs_for_ref('zerocracy/baza', sha)
    assert_equal(7, result[:total_count])
    assert_equal(7, result[:check_runs].count)
    result = o.check_runs_for_ref('zerocracy/judges-action', sha)
    assert_equal(7, result[:total_count])
    assert_equal(7, result[:check_runs].count)
    result = o.check_runs_for_ref('zerocracy/something', sha)
    assert_equal(0, result[:total_count])
    assert_instance_of(Array, result[:check_runs])
    assert_equal(0, result[:check_runs].count)
  end

  def test_fetches_fake_workflow_run
    WebMock.disable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    id = 10_438_531_072
    result = o.workflow_run('zerocracy/baza', id)
    assert_equal(id, result[:id])
    result = o.workflow_run('zerocracy/baza', 0)
    assert_equal(0, result[:id])
  end

  def test_fetches_fake_workflow_run_job
    WebMock.disable_net_connect!
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    id = 28_906_596_433
    result = o.workflow_run_job('zerocracy/baza', id)
    assert_equal(id, result[:id])
    result = o.workflow_run_job('zerocracy/baza', 0)
    assert_equal(0, result[:id])
  end

  def test_reads_quota
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    o = Fbe.octo(loog: Loog::VERBOSE, global: {}, options: Judges::Options.new({ 'github_api_pause' => 0.01 }))
    refute_nil(o.off_quota?)
  end

  def test_fetches_fake_not_found_users
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_raises(Octokit::NotFound) { o.user(404_001) }
    assert_raises(Octokit::NotFound) { o.user(404_002) }
  end

  def test_fetches_fake_not_found_repos
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_raises(Octokit::NotFound) { o.repository(404_123) }
    assert_raises(Octokit::NotFound) { o.repository(404_124) }
  end

  def test_fetches_fake_zerocracy_baza_repo
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal('zerocracy/baza', o.repository(1439)[:full_name])
    assert_equal('foo/bazz', o.repository(810)[:full_name])
  end

  def test_fake_repository_returns_api_url_by_string_name
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    repo = o.repository('zerocracy/fbe')
    assert_equal('https://api.github.com/repos/zerocracy/fbe', repo[:url])
    assert_equal('https://api.github.com/repos/zerocracy/fbe', repo['url'])
  end

  def test_fake_repository_returns_api_url_by_integer_id
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    repo = o.repository(42)
    assert_equal('https://api.github.com/repos/yegor256/test', repo[:url])
  end

  def test_fake_repository_returns_api_url_for_mapped_id
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    baza = o.repository(1439)
    assert_equal('https://api.github.com/repos/zerocracy/baza', baza[:url])
    bazz = o.repository(810)
    assert_equal('https://api.github.com/repos/foo/bazz', bazz[:url])
  end

  def test_fake_octokit_direct_repository_url
    fake = Fbe::FakeOctokit.new
    repo = fake.repository('octocat/Hello-World')
    assert_equal('https://api.github.com/repos/octocat/Hello-World', repo[:url])
  end

  def test_fake_repository_url_and_html_url_are_distinct
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    repo = o.repository('foo/bar')
    refute_equal(repo[:url], repo[:html_url])
    assert_equal('https://api.github.com/repos/foo/bar', repo[:url])
    assert_equal('https://github.com/foo/bar', repo[:html_url])
  end

  def test_fake_repository_url_format_matches_github_api
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    name = 'owner-org/repo-project'
    repo = o.repository(name)
    assert_match(%r{\Ahttps://api\.github\.com/repos/}, repo[:url])
    assert_includes(repo[:url], name)
  end

  def test_fetches_fake_issue_events_has_assigned_event
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.issue_events('foo/foo', 123)
    assert_instance_of(Array, result)
    assert_equal(7, result.size)
    event = result.find { _1[:event] == 'assigned' }
    assert_equal(608, event[:id])
    assert_pattern do
      event => {
        id: Integer,
        actor: { login: 'user2', id: 422, type: 'User' },
        event: 'assigned',
        created_at: Time,
        assignee: { login: 'user2', id: 422, type: 'User' },
        assigner: { login: 'user', id: 411, type: 'User' }
      }
    end
  end

  def test_fetches_fake_issue_events_has_assigned_and_unassigned_events
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    events = o.issue_events('foo/foo', 120)
    assert_instance_of(Array, events)
    assert_equal(2, events.size)
    events.first.then do |event|
      assert_pattern do
        event => {
          id: 1010,
          actor: { login: 'user2', id: 422, type: 'User' },
          event: 'assigned',
          created_at: Time,
          assignee: { login: 'user2', id: 422, type: 'User' },
          assigner: { login: 'user', id: 411, type: 'User' }
        }
      end
    end
    events.last.then do |event|
      assert_pattern do
        event => {
          id: 1011,
          actor: { login: 'user2', id: 422, type: 'User' },
          event: 'unassigned',
          created_at: Time,
          assignee: { login: 'user2', id: 422, type: 'User' },
          assigner: { login: 'user', id: 411, type: 'User' }
        }
      end
    end
  end

  def test_fetch_fake_issue_always_has_state
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    [42, 94, 144].each do |number|
      result = o.issue('yegor256/test', number)
      assert_equal('open', result[:state], "issue #{number} should have an open state")
    end
  end

  def test_fetch_fake_issue_and_pr
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.issue('yegor256/test', 142)
    assert_equal(Time.parse('2025-06-02 15:00:00 UTC'), result[:closed_at])
    assert_pattern do
      result => {
        id: 655,
        number: 142,
        user: { login: 'yegor256', id: 526_301, type: 'User' },
        state: 'closed',
        created_at: Time,
        updated_at: Time,
        closed_at: Time
      }
    end
    result = o.issue('yegor256/test', 143)
    assert_equal(Time.parse('2025-06-01 18:20:00 UTC'), result[:closed_at])
    assert_pattern do
      result => {
        id: 656,
        number: 143,
        user: { login: 'yegor256', id: 526_301, type: 'User' },
        state: 'closed',
        pull_request: { merged_at: nil },
        created_at: Time,
        updated_at: Time,
        closed_at: Time
      }
    end
  end

  def test_fetch_fake_issue_without_user
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.issue('yegor256/test', 94)
    refute_includes(result.keys, :user)
    assert_pattern do
      result => {
        id: Integer,
        number: 94,
        repo: Hash,
        pull_request: Hash,
        created_at: Time
      }
    end
  end

  def test_fetch_fake_pull_request
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    o.pull_request('yegor256/test', 29).then do |pr|
      assert_pattern do
        pr => {
          id: 42,
          number: 29,
          user: { login: 'user', id: 421 },
          created_at: Time,
          additions: 12,
          deletions: 5
        }
      end
    end
    o.pull_request('yegor256/test', 172).then do |pr|
      assert_pattern do
        pr => {
          id: 1_990_323_142,
          number: 172,
          user: { login: 'test', id: 88_084_038 },
          merged_at: Time,
          comments: 2,
          review_comments: 2,
          commits: 1,
          additions: 3,
          deletions: 3,
          changed_files: 2
        }
      end
    end
  end

  def test_fake_pull_request_base_repo_matches_requested_repo
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    [42, 95, 100, 172].each do |number|
      pr = o.pull_request('zerocracy/baza', number)
      assert_equal('zerocracy/baza', pr.dig(:base, :repo, :full_name), "for pull request #{number}")
      assert_kind_of(Integer, pr.dig(:base, :repo, :id), "for pull request #{number}")
    end
  end

  def test_fake_pull_request_keeps_base_sha_of_fixture
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    sha = o.pull_request('zerocracy/baza', 95).dig(:base, :sha)
    assert_equal('5643eb3c7a0ccb3b', sha, 'base sha of pull request 95 is not the one in the fixture')
  end

  def test_fetch_fake_pull_request_review_comments
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    o.pull_request_review_comments('yegor256/test', 100, 100_001).then do |comments|
      assert_kind_of(Array, comments)
      comments.each do |comment|
        assert_pattern { comment => { id: Integer, user: { login: String, id: Integer, type: String } } }
      end
    end
  end

  def test_fake_list_issues
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    o.list_issues('foo/bazz').first.then do |issue|
      assert_pattern do
        issue => {
          id: Integer,
          number: 144,
          repo: { full_name: 'foo/bazz' },
          user: { id: 526_301, ** },
          pull_request: Hash
        }
      end
    end
    o.list_issues('foo/bazz').slice(1..).each do |issue|
      assert_pattern do
        issue => {
          id: Integer,
          number: Integer,
          repo: { full_name: String },
          user: { id: Integer },
          pull_request: Hash,
          created_at: Time
        }
      end
    end
  end

  def test_fake_respond_to_auto_paginate
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_respond_to(o, :auto_paginate)
    assert_respond_to(o, :auto_paginate=)
  end

  def test_with_disable_auto_paginate
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    stub_request(:get, 'https://api.github.com/repos/foo/bar/issues?per_page=100')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: [{ number: 25, title: 'some title' }].to_json
      )
      .times(1)
    o = Fbe.octo(loog: fake_loog, global: {}, options: Judges::Options.new({}))
    assert(o.auto_paginate)
    issues =
      o.with_disable_auto_paginate do
        refute(o.auto_paginate)
        o.list_issues('foo/bar')
      end
    assert_kind_of(Array, issues)
    assert(o.auto_paginate)
  end

  def test_with_disable_auto_paginate_after_exception_leave_original_value
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    o = Fbe.octo(loog: fake_loog, global: {}, options: Judges::Options.new({}))
    assert(o.auto_paginate)
    assert_raises(Fbe::Error) do
      o.with_disable_auto_paginate do
        refute(o.auto_paginate)
        raise(Fbe::Error, 'some error')
      end
    end
    assert(o.auto_paginate)
  end

  def test_print_trace_counts_only_printed_requests
    loog = Loog::Buffer.new
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    stub_request(:get, %r{https://api.github.com/repos/foo/bar/issues/\d+}).to_return(
      body: '{"number":1}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new)
    total = 10
    total.times { |i| octo.issue('foo/bar', i + 1) }
    octo.print_trace!(max: 9_999)
    head, *lines = loog.to_s.lines.drop_while { |l| !l.include?('GitHub API trace') }
    shown, skipped = head.match(/URLs vs (\d+) requests, (\d+) fast ones skipped/).captures.map { |i| Integer(i, 10) }
    assert_equal(lines.sum { |l| Integer(l[/: (\d+) \(/, 1], 10) }, shown)
    assert_operator(shown + skipped, :>=, total)
  end

  def test_print_trace_when_quota_can_not_be_read
    loog = Loog::Buffer.new
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(
      body: '{"id":456,"full_name":"foo/bar"}', headers: { 'X-RateLimit-Remaining' => '220' }
    )
    octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new)
    octo.repository('foo/bar')
    octo.instance_variable_get(:@origin).define_singleton_method(:rate_limit!) do
      raise(Faraday::ConnectionFailed, 'GitHub is down')
    end
    octo.print_trace!(all: true)
    assert_includes(loog.to_s, 'quota unknown')
  end

  def test_print_trace
    loog = Loog::Buffer.new
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } },
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } },
      { body: '{"rate":{"remaining":222}}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/user/123').to_return do
      {
        status: 200,
        body: '{"id":123,"login":"test"}',
        headers: { 'X-RateLimit-Remaining' => '221' }
      }
    end
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(
      { status: 200, body: '{"id":456,"full_name":"foo/bar"}', headers: { 'X-RateLimit-Remaining' => '220' } },
      { status: 200, body: '{"id":456,"full_name":"foo/bar"}', headers: { 'X-RateLimit-Remaining' => '219' } }
    )
    octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new)
    octo.user(123)
    octo.repository('foo/bar')
    octo.repository('foo/bar')
    octo.print_trace!(all: true, max: 9_999)
    output = loog.to_s
    assert_includes(output, '3 URLs vs 4 requests')
    assert_includes(output, '219 quota left')
    assert_includes(output, '/rate_limit: 1')
    assert_includes(output, '/user/123: 1')
    assert_includes(output, '/repos/foo/bar: 2')
    repos = output.index('/repos/foo/bar: 2')
    users = output.index('/user/123: 1')
    assert_operator(repos, :<, users, 'URLs should be sorted by request count (highest first)')
  end

  def test_prints_only_real_requests
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub = stub_request(:get, 'https://api.github.com/user/123').to_return(
      status: 200,
      body: '{"id":123,"login":"test"}',
      headers: {
        'X-RateLimit-Remaining' => '222',
        'Content-Type' => 'application/json',
        'Cache-Control' => 'public, max-age=60, s-maxage=60',
        'Etag' => 'W/"2ff9dd4c3153f006830b2b8b721f6a4bb400a1eb81a2e1fa0a3b846ad349b9ec"',
        'Last-Modified' => 'Wed, 01 May 2025 20:00:00 GMT'
      }
    )
    Dir.mktmpdir do |dir|
      fcache = File.expand_path('test.db', dir)
      octo = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => fcache }))
      octo.user(123)
      loog = Loog::Buffer.new
      octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new({ 'sqlite_cache' => fcache }))
      WebMock.remove_request_stub(stub)
      octo.user(123)
      octo.print_trace!(all: true)
      refute_match('/user/123: 1', loog.to_s)
    end
  end

  def test_octo_not_trace_cached_requests
    WebMock.disable_net_connect!
    now = Time.now
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    stub_request(:get, 'https://api.github.com/repos/zerocracy/baza.rb')
      .to_return(
        status: 200,
        headers: {
          'date' => now.httpdate,
          'cache-control' => 'public, max-age=60, s-maxage=60',
          'last-modified' => (now - (6 * 60 * 60)).httpdate,
          'content-type' => 'application/json; charset=utf-8'
        },
        body: { id: 840_215_648, name: 'baza.rb' }.to_json
      )
      .times(1)
      .then
      .to_return(
        status: 200,
        headers: {
          'date' => (now + 70).httpdate,
          'cache-control' => 'public, max-age=60, s-maxage=60',
          'last-modified' => (now - (6 * 60 * 60)).httpdate,
          'content-type' => 'application/json; charset=utf-8'
        },
        body: { id: 840_215_648, name: 'baza.rb' }.to_json
      )
      .times(1)
      .then.to_raise(Fbe::Error, 'no more request to /repos/zerocracy/baza.rb')
    loog = Loog::Buffer.new
    o = Fbe.octo(loog:, global: {}, options: Judges::Options.new({}))
    o.print_trace!(all: true)
    Time.stub(:now, now) do
      5.times do
        o.repo('zerocracy/baza.rb')
      end
    end
    o.print_trace!(all: true)
    Time.stub(:now, now + 70) do
      25.times do
        o.repo('zerocracy/baza.rb')
      end
    end
    o.print_trace!(all: true)
    assert_requested(:get, 'https://api.github.com/repos/zerocracy/baza.rb', times: 2)
    output = loog.to_s
    assert_match('/repos/zerocracy/baza.rb: 1', output)
    refute_match('/repos/zerocracy/baza.rb: 5', output)
    refute_match('/repos/zerocracy/baza.rb: 25', output)
  end

  def test_trace_gets_cleared_after_print
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/user/456').to_return(
      status: 200,
      body: '{"id":456,"login":"testuser"}',
      headers: { 'X-RateLimit-Remaining' => '222' }
    )
    loog = Loog::Buffer.new
    octo = Fbe.octo(loog:, global: {}, options: Judges::Options.new)
    octo.user(456)
    octo.print_trace!(all: true)
    output = loog.to_s
    assert_includes(output, '/user/456: 1')
    octo.print_trace!(all: true)
    printed = loog.to_s.delete_prefix(output)
    assert_includes(printed, 'GitHub API trace is empty')
    refute_includes(printed, '/user/456')
  end

  {
    integer_maxsize: [{ 'sqlite_cache_maxsize' => 10_000_000 }, 10_000_000, 100_000],
    integer_maxvsize: [{ 'sqlite_cache_maxvsize' => 50_000 }, 100_000_000, 50_000],
    numeric_strings: [{ 'sqlite_cache_maxsize' => '10000000', 'sqlite_cache_maxvsize' => '50000' }, 10_000_000, 50_000],
    filesize_strings: [{ 'sqlite_cache_maxsize' => '10M', 'sqlite_cache_maxvsize' => '50K' }, 10_000_000, 50_000],
    defaults: [{}, 100_000_000, 100_000]
  }.each do |name, (sizes, maxsize, maxvsize)|
    define_method("test_sqlite_cache_sizes_with_#{name}") do
      Dir.mktmpdir do |dir|
        options = Judges::Options.new(sizes.merge('sqlite_cache' => File.join(dir, 'cache.db'), 'github_token' => ''))
        constructor = Fbe::Middleware::SqliteStore.method(:new)
        store = nil
        factory =
          lambda do |*args, **kwargs|
            assert_equal(maxsize, kwargs[:maxsize])
            assert_equal(maxvsize, kwargs[:maxvsize])
            store = constructor.call(*args, **kwargs)
          end
        Fbe::Middleware::SqliteStore.stub(:new, factory) do
          refute_nil(Fbe.octo(loog: Loog::NULL, global: {}, options:))
        end
        refute_nil(store, 'SQLite cache must be configured')
      end
    end
  end

  def test_works_via_sqlite_store
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    Dir.mktmpdir do |dir|
      cache = File.expand_path('test.db', dir)
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      stub = stub_request(:get, 'https://api.github.com/user/42').to_return(
        status: 200,
        body: { login: 'user1' }.to_json,
        headers: {
          'Content-Type' => 'application/json',
          'Cache-Control' => 'public, max-age=60, s-maxage=60',
          'Etag' => 'W/"2ff9dd4c3153f006830b2b8b721f6a4bb400a1eb81a2e1fa0a3b846ad349b9ec"',
          'Last-Modified' => 'Wed, 01 May 2025 20:00:00 GMT'
        }
      )
      assert_equal('user1', o.user_name_by_id(42))
      WebMock.remove_request_stub(stub)
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      assert_equal('user1', o.user_name_by_id(42))
    end
  end

  def test_through_sqlite_store_when_broken_token
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    Dir.mktmpdir do |dir|
      file = File.expand_path('test.db', dir)
      stub_request(:get, 'https://api.github.com/user/4242').to_return(status: 401)
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => file }))
      assert_raises(StandardError) do
        assert_equal('user1', o.user_name_by_id(4242))
      end
      assert_path_exists(file)
    end
  end

  def test_sqlite_store_for_use_in_different_versions
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    Dir.mktmpdir do |dir|
      stub =
        stub_request(:get, 'https://api.github.com/user/42')
          .to_return(
            status: 200,
            body: { login: 'user1' }.to_json,
            headers: {
              'Content-Type' => 'application/json',
              'Cache-Control' => 'public, max-age=60, s-maxage=60',
              'Etag' => 'W/"2ff9dd4c3153f006830b2b8b721f6a4bb400a1eb81a2e1fa0a3b846ad349b9ec"',
              'Last-Modified' => 'Wed, 01 May 2025 20:00:00 GMT'
            }
          )
      cache = File.expand_path('test.db', dir)
      Fbe.stub_const(:VERSION, '0.0.1') do
        o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
        assert_equal('user1', o.user_name_by_id(42))
      end
      WebMock.remove_request_stub(stub)
      stub_request(:get, 'https://api.github.com/user/42')
        .to_return(
          status: 200,
          body: { login: 'user2' }.to_json,
          headers: {
            'Content-Type' => 'application/json',
            'Cache-Control' => 'public, max-age=60, s-maxage=60',
            'Etag' => 'W/"2ff9dd4c3153f006830b2b8b721f6a4bb400a1eb81a2e1fa0a3b846ad349b9ec"',
            'Last-Modified' => 'Wed, 01 May 2025 20:00:00 GMT'
          }
        )
      Fbe.stub_const(:VERSION, '0.0.2') do
        o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
        assert_equal('user2', o.user_name_by_id(42))
      end
    end
  end

  def test_fetch_rate_limit_by_making_new_request
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{"rate":{"remaining":321}}', headers: { 'X-RateLimit-Remaining' => '321' } }
    )
    loog = Loog::Buffer.new
    o = Fbe.octo(loog:, global: {}, options: Judges::Options.new)
    refute_predicate(o, :off_quota?)
    assert_match(/321 GitHub API quota left/, loog.to_s)
    o.print_trace!(all: true)
    assert_match(/321 quota left/, loog.to_s)
  end

  def test_throttling_request_to_rate_limit
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
      .then.to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4900' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 4900, 'reset' => 1_672_531_200 } }.to_json
      )
      .then.to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4800' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 4800, 'reset' => 1_672_531_200 } }.to_json
      )
      .then.to_raise(Fbe::Error, 'no more request to /rate_limit')
    stub_request(:get, 'https://api.github.com/user/1')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { 'id' => 1, 'login' => 'user1' }.to_json
      ).times(1)
    stub_request(:get, 'https://api.github.com/user/111')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { 'id' => 111, 'login' => 'user111' }.to_json
      )
      .times(201)
      .then.to_raise(Fbe::Error, 'no more request to /user/111')
    loog = Loog::Buffer.new
    o = Fbe.octo(loog:, global: {}, options: Judges::Options.new({}))
    o.user(1)
    o.print_trace!(all: true)
    201.times do
      o.user(111)
      o.rate_limit!.remaining
    end
    o.print_trace!(all: true)
    output = loog.to_s
    assert_requested(:get, 'https://api.github.com/user/1', times: 1)
    assert_requested(:get, 'https://api.github.com/user/111', times: 201)
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 3)
    assert_match('2 URLs vs 2 requests', output)
    assert_match('/user/1: 1', output)
    assert_match('/rate_limit: 1', output)
    assert_match('2 URLs vs 203 requests', output)
    assert_match('/user/111: 201', output)
    assert_match('/rate_limit: 2', output)
  end

  def test_octo_http_cache_middleware_located_in_end_of_chain
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    o = Fbe.octo(loog: fake_loog, global: {}, options: Judges::Options.new({}))
    assert_equal('Faraday::HttpCache', o.middleware.handlers.last.name, <<~MSG.strip.gsub!(/\s+/, ' '))
      Faraday::HttpCache middleware must be located in the end of chain middlewares,
      because the Oktokit client change Faraday::HttpCache position to the last,
      for more info, see: https://github.com/zerocracy/fbe/issues/230#issuecomment-3020551743 and
      https://github.com/octokit/octokit.rb/blob/ea3413c3174571e87c83d358fc893cc7613091fa/lib/octokit/connection.rb#L109-L119
    MSG
  end

  def test_octo_cache_still_available_on_duration_of_age
    WebMock.disable_net_connect!
    now = Time.now
    age = 60
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    Dir.mktmpdir do |dir|
      cache = File.expand_path('t.db', dir)
      o = Fbe.octo(loog: fake_loog, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      stub_request(:get, 'https://api.github.com/repositories/798641472').to_return(
        status: 200,
        body: { id: 798_641_472, name: 'factbase' }.to_json,
        headers: {
          'Date' => now.httpdate,
          'Content-Type' => 'application/json; charset=utf-8',
          'Cache-Control' => "public, max-age=#{age}, s-maxage=#{age}",
          'Etag' => 'W/"f5f1ea995fd7266816f681aca5a81f539420c469070a47568bebdaa3055487bc"',
          'Last-Modified' => 'Fri, 04 Jul 2025 13:39:42 GMT'
        }
      ).times(1).then.to_raise(Fbe::Error, 'no more request to /repositories/798641472')
      assert_equal('factbase', o.repo(798_641_472)['name'])
      Time.stub(:now, now + age - 1) do
        assert_equal('factbase', o.repo(798_641_472)['name'])
      end
      stub_request(:get, 'https://api.github.com/repositories/798641472').to_return(
        status: 200,
        body: { id: 798_641_472, name: 'factbase_changed' }.to_json,
        headers: {
          'Date' => (now + age).httpdate,
          'Content-Type' => 'application/json; charset=utf-8',
          'Cache-Control' => "public, max-age=#{age}, s-maxage=#{age}",
          'Etag' => 'W/"f5f1ea995fd7266816f681aca5a81f539420c469070a47568bebdaa3055487be"',
          'Last-Modified' => 'Fri, 04 Jul 2025 13:39:42 GMT'
        }
      ).times(1).then.to_raise(Fbe::Error, 'no more request to /repositories/798641472')
      Time.stub(:now, now + age) do
        assert_equal('factbase_changed', o.repo(798_641_472)['name'])
      end
      Time.stub(:now, now + (2 * age) - 1) do
        assert_equal('factbase_changed', o.repo(798_641_472)['name'])
      end
    end
  end

  def test_octo_with_set_sqlite_cache_min_age
    WebMock.disable_net_connect!
    now = Time.now
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' },
        body: { 'rate' => { 'limit' => 5000, 'remaining' => 5000, 'reset' => 1_672_531_200 } }.to_json
      )
    Dir.mktmpdir do |dir|
      cache = File.expand_path('t.db', dir)
      options = Judges::Options.new({ 'sqlite_cache' => cache, 'sqlite_cache_min_age' => 120 })
      o = Fbe.octo(loog: fake_loog, global: {}, options:)
      stub_request(:get, 'https://api.github.com/repositories/798641472').to_return(
        status: 200,
        body: { id: 798_641_472, name: 'factbase' }.to_json,
        headers: {
          'Date' => now.httpdate,
          'Content-Type' => 'application/json; charset=utf-8',
          'Cache-Control' => 'public, max-age=60, s-maxage=60',
          'Etag' => 'W/"f5f1ea995fd7266816f681aca5a81f539420c469070a47568bebdaa3055487bc"',
          'Last-Modified' => 'Fri, 04 Jul 2025 13:39:42 GMT'
        }
      ).times(1).then.to_raise(Fbe::Error, 'no more request to /repositories/798641472')
      Time.stub(:now, now) do
        assert_equal('factbase', o.repo(798_641_472)['name'])
      end
      Time.stub(:now, now + 50) do
        assert_equal('factbase', o.repo(798_641_472)['name'])
      end
      Time.stub(:now, now + 100) do
        assert_equal('factbase', o.repo(798_641_472)['name'])
      end
      stub_request(:get, 'https://api.github.com/repositories/798641472').to_return(
        status: 200,
        body: { id: 798_641_472, name: 'factbase_changed' }.to_json,
        headers: {
          'Date' => (now + 120).httpdate,
          'Content-Type' => 'application/json; charset=utf-8',
          'Cache-Control' => 'public, max-age=60, s-maxage=60',
          'Etag' => 'W/"f5f1ea995fd7266816f681aca5a81f539420c469070a47568bebdaa3055487bc"',
          'Last-Modified' => 'Fri, 04 Jul 2025 13:39:42 GMT'
        }
      )
      Time.stub(:now, now + 120) do
        assert_equal('factbase_changed', o.repo(798_641_472)['name'])
      end
    end
  end

  def test_fake_accept_repository_invitation
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert(o.accept_repository_invitation(1))
    assert_raises(Octokit::NotFound) { o.accept_repository_invitation(404_000) }
  end

  def test_fake_repositories
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    repos = o.repositories('yegor256')
    assert_equal(2, repos.size)
    assert_equal('yegor256/judges', repos[0][:full_name])
    assert_equal('yegor256/factbase', repos[1][:full_name])
  end

  def test_fake_answer_reads_the_three_ways_a_real_one_reads
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    r = o.repository('foo/bar')
    assert_equal('foo/bar', r.full_name)
    assert_equal('foo/bar', r[:full_name])
    assert_equal('foo/bar', r['full_name'])
  end

  def test_fake_resources_keep_the_agent_of_their_client
    first = Fbe::FakeOctokit.new
    second = Fbe::FakeOctokit.new
    events = first.repository_events('foo/bar')
    assert_same(events.first._agent, events.last._agent)
    assert_same(events.first._agent, first.repository('foo/bar')._agent)
    refute_same(events.first._agent, second.repository('foo/bar')._agent)
  end

  def test_fake_releases
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    list = o.releases('yegor256/test')
    assert_equal(2, list.size)
    refute_equal(list[0][:id], list[1][:id])
    refute_equal(list[0][:tag_name], list[1][:tag_name])
    rel = o.release('https://example.com')
    assert_equal('0.19.0', rel[:tag_name])
  end

  def test_fake_release_resources_can_be_fetched_and_distinguished
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    releases = o.releases('foo/bar')
    refute_equal(releases.first[:node_id], releases.last[:node_id])
    refute_equal(releases.first[:node_id], o.releases('foo/baz').first[:node_id])
    assert_equal(releases.first[:node_id], o.releases('Foo/Bar').first[:node_id])
    releases.each do |release|
      assert_equal("https://api.github.com/repos/foo/bar/releases/#{release[:id]}", release[:url])
      fetched = o.release(release[:url])
      assert_equal(release[:id], fetched[:id])
      assert_equal(release[:node_id], fetched[:node_id])
      assert_equal(release[:tag_name], fetched[:tag_name])
    end
  end

  def test_fake_milestones
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    list = o.list_milestones('yegor256/test', state: 'all')
    assert_equal([1, 2], list.map { |m| m[:number] })
    refute_equal(list.first[:id], list.last[:id])
    list.each do |m|
      refute_empty(m[:title])
      assert_equal('open', m[:state])
      assert_kind_of(Time, m[:created_at])
      assert_kind_of(Integer, m.dig(:creator, :id))
    end
    assert_kind_of(Time, list.first[:due_on])
    assert_nil(list.last[:due_on])
  end

  def test_fake_milestone_options
    o = Fbe::FakeOctokit.new
    assert_equal(
      o.list_milestones('foo/bar').map { |m| m[:number] },
      o.list_milestones('foo/bar', { state: 'all' }).map { |m| m[:number] }
    )
  end

  def test_fake_pull_requests
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    prs = o.pull_requests('yegor256/test', state: 'all')
    assert_equal(2, prs.size)
    assert_equal(100, prs[0][:number])
    assert_equal(95, prs[1][:number])
  end

  def test_fake_pull_requests_default_to_open
    o = Fbe::FakeOctokit.new
    assert_equal([95], o.pull_requests('foo/bar').map { |p| p[:number] })
  end

  def test_fake_pull_requests_filter_by_state
    o = Fbe::FakeOctokit.new
    assert_equal([95], o.pull_requests('foo/bar', state: 'open').map { |p| p[:number] })
    assert_equal([100], o.pull_requests('foo/bar', state: 'closed').map { |p| p[:number] })
    assert_equal([100, 95], o.pull_requests('foo/bar', state: 'all').map { |p| p[:number] })
  end

  def test_fake_pull_request_reviews
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    reviews = o.pull_request_reviews('yegor256/test', 100)
    assert_equal(2, reviews.size)
    assert_equal('CHANGES_REQUESTED', reviews[0][:state])
  end

  def test_fake_pull_request_matches_the_list
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    o.pull_requests('yegor256/test', state: 'all').each do |listed|
      fetched = o.pull_request('yegor256/test', listed[:number])
      assert_equal(listed[:id], fetched[:id])
      assert_equal(listed[:state], fetched[:state])
    end
  end

  def test_fake_issue_counts_its_comments
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal(o.issue_comments('foo/bar', 42).size, o.issue('foo/bar', 42)[:comments])
  end

  def test_fake_comment_reactions_match_their_count
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    o.pull_request_comments('foo/bar', 42).each do |comment|
      assert_equal(
        o.pull_request_review_comment_reactions('foo/bar', comment[:id]).size,
        comment.dig(:reactions, :total_count)
      )
    end
  end

  def test_fake_review_comments
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal(o.pull_request_comments('yegor256/test', 100), o.review_comments('yegor256/test', 100))
  end

  def test_fake_create_commit_comment
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.create_commit_comment('yegor256/test', 'abc123', 'test comment')
    assert_equal('abc123', result[:commit_id])
    assert_equal('test comment', result[:body])
  end

  def test_fake_search_issues_with_merged
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.search_issues('repo:foo/bar type:pr is:merged')
    assert_equal(1, result[:total_count])
    assert_equal(10, result[:items][0][:number])
  end

  def test_fake_commits_since
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    commits = o.commits_since('yegor256/test', Time.now - 86_400)
    assert_equal(2, commits.size)
    assert_equal(123, commits[0][:stats][:total])
  end

  def test_fake_commits
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    commits = o.commits('yegor256/test', per_page: 1)
    refute_empty(commits)
  end

  def test_fake_last_response
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_nil(o.last_response.rels[:last])
  end

  def test_fake_get
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert_equal({}, o.get('/user'))
  end

  def test_fake_get_of_rate_limit_agrees_with_rate_limit
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    json = o.get('/rate_limit')
    assert_equal(o.rate_limit.remaining, json.dig(:rate, :remaining))
    assert_equal(o.rate_limit.remaining, json.dig(:resources, :core, :remaining))
    assert_predicate(json.dig(:resources, :search, :remaining), :positive?)
  end

  def test_fake_search_commits
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.search_commits('repo:yegor256/test')
    assert_equal(3, result[:total_count])
  end

  def test_fake_issue_timeline
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    events = o.issue_timeline('yegor256/test', 42)
    assert_equal(4, events.size)
    assert_equal('renamed', events[0][:event])
    assert_match(/issue_type_/, events[2][:event])
    assert_match(/issue_type_/, events[3][:event])
  end

  def test_fake_repository_events
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    events = o.repository_events('yegor256/test')
    assert_equal(5, events.size)
  end

  def test_fake_repository_events_come_newest_first
    seed = Random.new_seed
    repo = "яндекс/тест-#{Random.new(seed).rand(1_000_000)}"
    ids = Fbe::FakeOctokit.new.repository_events(repo, {}).map { Integer(_1[:id], 10) }
    assert_equal(ids.sort.reverse!, ids, "events of #{repo} are not newest first (seed: #{seed})")
  end

  def test_fake_repository_events_start_with_the_newest
    seed = Random.new_seed
    repo = "zerocracy/#{'ж' * Random.new(seed).rand(1..100)}"
    ids = Fbe::FakeOctokit.new.repository_events(repo, {}).map { Integer(_1[:id], 10) }
    assert_equal(ids.max, ids.first, "the first event of #{repo} is not the newest one (seed: #{seed})")
  end

  def test_fake_repository_events_dont_repeat_ids
    seed = Random.new_seed
    repo = "#{Random.new(seed).rand(1_000_000)}/ünïcødé"
    ids = Fbe::FakeOctokit.new.repository_events(repo, {}).map { _1[:id] }
    assert_equal(ids.uniq, ids, "events of #{repo} carry repeating ids (seed: #{seed})")
  end

  def test_fake_repository_events_order_dont_depend_on_repo
    seed = Random.new_seed
    rand = Random.new(seed)
    one = Fbe::FakeOctokit.new.repository_events("a/#{rand.rand(1_000_000)}", {})
    two = Fbe::FakeOctokit.new.repository_events("ы/#{'д' * rand.rand(1..50)}", {})
    shape = ->(events) { events.map { |event| [event[:type], event[:payload][:action]] } }
    assert_equal(shape.call(one), shape.call(two), "event order differs by repository (seed: #{seed})")
    assert_empty(one.map { _1[:id] } & two.map { _1[:id] }, "two repositories share an event ID (seed: #{seed})")
  end

  def test_fake_repository_events_keep_order_between_calls
    seed = Random.new_seed
    repo = "#{'щ' * Random.new(seed).rand(1..80)}/тест"
    o = Fbe::FakeOctokit.new
    one = o.repository_events(repo, {}).map { _1[:id] }
    two = o.repository_events(repo, {}).map { _1[:id] }
    assert_equal(one, two, "events of #{repo} come in another order on a second call (seed: #{seed})")
  end

  def test_fake_repository_events_come_newest_first_through_octo
    seed = Random.new_seed
    repo = "yegor256/#{Random.new(seed).rand(1_000_000)}"
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    ids = o.repository_events(repo, {}).map { Integer(_1[:id], 10) }
    assert_equal(ids.sort.reverse!, ids, "events of #{repo} from octo are not newest first (seed: #{seed})")
  end

  def test_fake_pull_request_comments
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    comments = o.pull_request_comments('yegor256/test', 42)
    assert_equal(2, comments.size)
  end

  def test_fake_issue_comments
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    comments = o.issue_comments('yegor256/test', 42)
    assert_equal(2, comments.size)
  end

  def test_fake_issue_comment_reactions
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    reactions = o.issue_comment_reactions('yegor256/test', 1_709_082_318)
    assert_equal(1, reactions.size)
    assert_equal('heart', reactions[0][:content])
  end

  def test_fake_pull_request_review_comment_reactions
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    reactions = o.pull_request_review_comment_reactions('yegor256/test', 1_709_082_318)
    assert_equal(1, reactions.size)
    assert_equal('heart', reactions[0][:content])
  end

  def test_fake_compare
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.compare('yegor256/test', 'abc', 'def')
    assert_equal('diverged', result[:status])
    assert_equal(1, result[:ahead_by])
  end

  def test_fake_tree
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.tree('yegor256/test', 'abc')
    refute(result[:truncated])
  end

  def test_fake_contributors
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    contribs = o.contributors('yegor256/test')
    assert_equal(7, contribs.size)
  end

  def test_fake_user_repository_invitations
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    invs = o.user_repository_invitations
    assert_equal(2, invs.size)
  end

  def test_fake_organization_memberships
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    mems = o.organization_memberships
    assert_equal(2, mems.size)
  end

  def test_fake_update_organization_membership
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.update_organization_membership('zerocracy')
    assert_equal('active', result[:state])
  end

  def test_fake_remove_organization_membership
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    assert(o.remove_organization_membership('zerocracy', 'yegor256'))
  end

  def test_milestone_state_excludes_open_milestones_from_a_closed_listing
    client = Fbe::FakeOctokit.new
    assert_empty(client.list_milestones('foo/bar', state: 'closed'))
    assert_equal([1, 2], client.list_milestones('foo/bar', state: 'open').map(&:number))
  end

  def test_fake_repository_workflow_runs
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    result = o.repository_workflow_runs('yegor256/test')
    assert_equal(2, result[:total_count])
    result[:workflow_runs].each { |run| assert_equal('completed', run[:status]) }
  end

  def test_run_window_filters_the_count_before_paging
    client = Fbe::FakeOctokit.new
    client.define_singleton_method(:random_time) { Time.utc(2026, 1, 8, 12) }
    empty = client.repository_workflow_runs('foo/bar', created: '2026-01-01..2026-01-07', per_page: 1)
    assert_equal(0, empty.total_count)
    assert_empty(empty.workflow_runs)
    window = '2026-01-07T12:00:00Z..2026-01-09T12:00:00Z'
    first = client.repository_workflow_runs('foo/bar', created: window, per_page: 1)
    second = client.repository_workflow_runs('foo/bar', created: window, per_page: 1, page: 2)
    assert_equal(2, first.total_count)
    assert_equal([10_438_531_072], first.workflow_runs.map(&:id))
    assert_equal([10_438_531_073], second.workflow_runs.map(&:id))
  end

  def test_run_window_honors_day_and_timestamp_boundaries
    client = Fbe::FakeOctokit.new
    client.define_singleton_method(:random_time) { Time.utc(2026, 1, 8, 12) }
    %w[2026-01-08 >=2026-01-08 2026-01-08..* *..2026-01-08].each do |created|
      assert_equal(2, client.repository_workflow_runs('foo/bar', created:).total_count, created)
    end
    %w[>2026-01-08 <2026-01-08T12:00:00Z].each do |created|
      assert_equal(0, client.repository_workflow_runs('foo/bar', created:).total_count, created)
    end
  end

  def test_run_window_keeps_creation_dates_stable_between_pages
    client = Fbe::FakeOctokit.new
    clock = Time.utc(2026, 1, 8, 12)
    client.define_singleton_method(:random_time) { clock }
    first = client.repository_workflow_runs('foo/bar', created: '2026-01-08', per_page: 1)
    clock += 86_400
    second = client.repository_workflow_runs('foo/bar', created: '2026-01-08', per_page: 1, page: 2)
    assert_equal(2, first.total_count)
    assert_equal(first.total_count, second.total_count)
    assert_equal([10_438_531_073], second.workflow_runs.map(&:id))
    assert_equal(first.workflow_runs.first.created_at, client.workflow_run('foo/bar', 10_438_531_072).created_at)
  end

  def test_fake_workflow_run_always_has_status
    o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'testing' => true }))
    [10_438_531_072, 10_438_531_077, 999].each do |id|
      result = o.workflow_run('yegor256/test', id)
      assert_equal('completed', result[:status], "for workflow run #{id}")
      refute_nil(result[:head_sha], "for workflow run #{id}")
      refute_nil(result[:repository], "for workflow run #{id}")
    end
  end

  def test_octo_requires_global_options_and_loog
    err =
      assert_raises(Fbe::Error) do
        Fbe.octo(global: nil, options: Judges::Options.new({ 'testing' => true }), loog: Loog::NULL)
      end
    assert_equal('The $global is not set', err.message)
    err =
      assert_raises(Fbe::Error) do
        Fbe.octo(global: {}, options: nil, loog: Loog::NULL)
      end
    assert_equal('The $options is not set', err.message)
    err =
      assert_raises(Fbe::Error) do
        Fbe.octo(global: {}, options: Judges::Options.new({ 'testing' => true }), loog: nil)
      end
    assert_equal('The $loog is not set', err.message)
  end

  def test_octo_is_memoized_in_one_global
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    one = Fbe.octo(global:, options:, loog: Loog::NULL)
    two = Fbe.octo(global:, options:, loog: Loog::NULL)
    assert_same(one, two)
  end

  def test_octo_serves_a_23_5_hour_old_cache_entry
    WebMock.disable_net_connect!
    now = Time.now
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    Dir.mktmpdir do |dir|
      cache = File.expand_path('t.db', dir)
      stub_request(:get, 'https://api.github.com/repositories/798641472')
        .to_return(
          status: 200,
          body: { id: 798_641_472, name: 'factbase' }.to_json,
          headers: {
            'Date' => now.httpdate,
            'Content-Type' => 'application/json; charset=utf-8',
            'Cache-Control' => 'public, max-age=86400, s-maxage=86400'
          }
        )
        .times(1)
        .then.to_raise(Fbe::Error, 'no more request to /repositories/798641472')
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      assert_equal('factbase', o.repo(798_641_472)['name'])
      Time.stub(:now, now + (23.5 * 60 * 60)) do
        o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
        assert_equal('factbase', o.repo(798_641_472)['name'])
      end
    end
  end

  def test_octo_does_not_cache_a_response_over_100k
    WebMock.disable_net_connect!
    now = Time.now
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    Dir.mktmpdir do |dir|
      cache = File.expand_path('t.db', dir)
      stub = stub_request(:get, 'https://api.github.com/repositories/798641472')
        .to_return(
          status: 200,
          body: { id: 798_641_472, name: 'x' * 100_100 }.to_json,
          headers: {
            'Date' => now.httpdate,
            'Content-Type' => 'application/json; charset=utf-8',
            'Cache-Control' => 'public, max-age=86400, s-maxage=86400'
          }
        )
      o = Fbe.octo(loog: Loog::NULL, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      assert_equal(100_100, o.repo(798_641_472)['name'].length)
      WebMock.remove_request_stub(stub)
      stub_request(:get, 'https://api.github.com/repositories/798641472').to_return(
        status: 200,
        body: { id: 798_641_472, name: 'changed' }.to_json,
        headers: {
          'Date' => now.httpdate,
          'Content-Type' => 'application/json; charset=utf-8',
          'Cache-Control' => 'public, max-age=86400, s-maxage=86400'
        }
      )
      assert_equal('changed', o.repo(798_641_472)['name'])
    end
  end

  def test_octo_pins_default_cache_sizes_and_ttl_in_the_store
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    arguments = nil
    opener = Fbe::Middleware::SqliteStore.method(:new)
    loog = Loog::Buffer.new
    Dir.mktmpdir do |dir|
      cache = File.expand_path('t.db', dir)
      Fbe::Middleware::SqliteStore.stub(
        :new, lambda do |*args, **kwargs|
          arguments = kwargs
          opener.call(*args, **kwargs)
        end
      ) do
        Fbe.octo(loog:, global: {}, options: Judges::Options.new({ 'sqlite_cache' => cache }))
      end
      assert_match(/max size: 95\.37 MiB, max vsize: 97\.66 KiB/, loog.to_s, 'pins the decimal 100M/100K defaults')
    end
    assert_equal(
      { maxsize: 100_000_000, maxvsize: 100_000, ttl: 24 },
      arguments.slice(:maxsize, :maxvsize, :ttl),
      'pins the limits and the TTL the store actually receives'
    )
  end

  def test_octo_does_not_send_an_empty_token
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    stub_request(:get, 'https://api.github.com/user/42').to_return(
      body: { login: 'dude56' }.to_json, headers: { 'Content-Type' => 'application/json' }
    )
    loog = Loog::Buffer.new
    o = Fbe.octo(loog:, global: {}, options: Judges::Options.new({ 'github_token' => '' }))
    assert_match(/The GitHub API token is an empty string, won't use it/, loog.to_s)
    o.user(42)
    assert_requested(:get, 'https://api.github.com/user/42') { |req| req.headers['Authorization'].nil? }
  end

  def test_fake_search_closes_every_item_of_a_closed_query
    found = Fbe::FakeOctokit.new.search_issues('repo:foo/bar type:issue closed:>2024-08-01')[:items]
    assert_empty(found.reject { |i| i[:state] == 'closed' && i[:closed_at].is_a?(Time) && i[:user] }, found.inspect)
  end

  def test_fake_search_marks_every_pull_as_a_pull
    found = Fbe::FakeOctokit.new.search_issues('repo:foo/bar type:pr is:unmerged')[:items]
    assert_empty(found.reject { |i| i.key?(:pull_request) && i[:state] == 'open' && i[:closed_at].nil? }, found.inspect)
  end
end
