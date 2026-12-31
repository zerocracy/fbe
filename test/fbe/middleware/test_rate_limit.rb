# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'webmock'
require_relative '../../../lib/fbe'
require_relative '../../../lib/fbe/middleware'
require_relative '../../../lib/fbe/middleware/rate_limit'
require_relative '../../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class RateLimitTest < Fbe::Test
  def test_caches_payload_on_first_call
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    response = conn.get('/rate_limit')
    assert_equal(200, response.status)
    assert_equal(4999, response.body['rate']['remaining'])
  end

  def test_returns_cached_response_on_subsequent_calls
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    conn = create_connection
    conn.get('/rate_limit')
    response = conn.get('/rate_limit')
    assert_equal(200, response.status)
    assert_equal(4999, response.body['rate']['remaining'])
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
  end

  def test_decrements_remaining_count_for_non_rate_limit_requests
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, body: payload.to_json, headers: {
          'Content-Type' => 'application/json',
          'X-RateLimit-Remaining' => '4999'
        }
      )
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login": "test"}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/user')
    response = conn.get('/rate_limit')
    assert_equal(4998, response.body['rate']['remaining'])
    assert_equal('4998', response.headers['x-ratelimit-remaining'])
  end

  def test_updates_remaining_count_from_non_rate_limit_response_header
    tracker = {}
    stub_request(:get, 'https://api.github.com/user')
      .to_return(
        status: 200,
        body: '{"login": "test"}',
        headers: {
          'Content-Type' => 'application/json',
          'X-RateLimit-Remaining' => '1'
        }
      )
    conn = create_connection(tracker)
    conn.get('/user')
    assert_equal(1, tracker[:rate_limit].remaining)
  end

  def test_refreshes_cache_after_hundred_requests
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    refreshed = { 'rate' => { 'limit' => 5000, 'remaining' => 4950, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .then
      .to_return(status: 200, body: refreshed.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login": "test"}', headers: { 'Content-Type' => 'application/json' })
      .times(100)
    conn = create_connection
    conn.get('/rate_limit')
    99.times { conn.get('/user') }
    assert_equal(4900, conn.get('/rate_limit').body['rate']['remaining'], 'the 99th request must still use the cache')
    conn.get('/user')
    response = conn.get('/rate_limit')
    assert_equal(4950, response.body['rate']['remaining'])
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 2)
  end

  def test_handles_response_without_rate_data
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    response = conn.get('/rate_limit')
    assert_equal(200, response.status)
    assert_empty(response.body)
  end

  def test_leaves_remaining_unknown_when_response_has_no_count
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(
        status: 200, body: '{}', headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4999' }
      )
    tracker = {}
    conn = create_connection(tracker)
    conn.get('/rate_limit')
    assert_nil(tracker[:rate_limit].remaining)
    conn.get('/user')
    assert_equal(4999, tracker[:rate_limit].remaining)
  end

  def test_reads_the_header_when_the_body_has_no_rate
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(
        status: 200, body: '{}', headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4321' }
      )
    tracker = {}
    create_connection(tracker).get('/rate_limit')
    assert_equal(4321, tracker[:rate_limit].remaining)
  end

  def test_handles_zero_remaining_count
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 1, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login": "test"}', headers: { 'Content-Type' => 'application/json' })
      .times(2)
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/user')
    conn.get('/user')
    response = conn.get('/rate_limit')
    assert_equal(0, response.body['rate']['remaining'])
  end

  def test_decrements_search_remaining_for_search_requests
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=foo')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/search/issues?q=foo')
    response = conn.get('/rate_limit')
    assert_equal(29, response.body['resources']['search']['remaining'])
    assert_equal(4999, response.body['rate']['remaining'])
  end

  def test_search_request_does_not_decrement_core_remaining
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/code?q=bar')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/search/code?q=bar')
    response = conn.get('/rate_limit')
    assert_equal(4999, response.body['rate']['remaining'])
  end

  def test_non_search_request_does_not_decrement_search_remaining
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login":"x"}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/user')
    response = conn.get('/rate_limit')
    assert_equal(30, response.body['resources']['search']['remaining'])
    assert_equal(4998, response.body['rate']['remaining'])
    assert_equal(4998, response.body['resources']['core']['remaining'])
  end

  def test_search_remaining_survives_repeated_search_calls_within_cache_window
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    stub_request(:get, 'https://api.github.com/search/issues?q=z')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
      .times(25)
    conn = create_connection
    conn.get('/rate_limit')
    25.times { conn.get('/search/issues?q=z') }
    response = conn.get('/rate_limit')
    assert_equal(5, response.body['resources']['search']['remaining'])
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
  end

  def test_search_remaining_clamps_at_zero
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 1, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=z')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
      .times(3)
    conn = create_connection
    conn.get('/rate_limit')
    3.times { conn.get('/search/issues?q=z') }
    response = conn.get('/rate_limit')
    assert_equal(0, response.body['resources']['search']['remaining'])
  end

  def test_restores_the_counter_at_zero_after_a_failed_request
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 1, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 1, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 1, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    stub_request(:get, 'https://api.github.com/user').to_raise(Faraday::ConnectionFailed.new('no network'))
    conn = create_connection
    conn.get('/rate_limit')
    assert_raises(Faraday::ConnectionFailed) { conn.get('/user') }
    assert_equal(1, conn.get('/rate_limit').body['resources']['core']['remaining'])
  end

  def test_does_not_count_a_failed_request_towards_the_refresh
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login": "test"}', headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/broken').to_raise(Faraday::ConnectionFailed.new('no network'))
    conn = create_connection
    conn.get('/rate_limit')
    99.times { conn.get('/user') }
    assert_raises(Faraday::ConnectionFailed) { conn.get('/broken') }
    conn.get('/rate_limit')
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
  end

  def test_gives_nothing_back_when_the_quota_is_out
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 0, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 0, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 0, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    stub_request(:get, 'https://api.github.com/user').to_raise(Faraday::ConnectionFailed.new('no network'))
    conn = create_connection
    conn.get('/rate_limit')
    assert_raises(Faraday::ConnectionFailed) { conn.get('/user') }
    assert_equal(0, conn.get('/rate_limit').body['resources']['core']['remaining'])
  end

  def test_restores_the_search_counter_at_zero
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 1, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 1, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 1, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    stub_request(:get, 'https://api.github.com/search/issues?q=z').to_raise(Faraday::ConnectionFailed.new('nope'))
    conn = create_connection
    conn.get('/rate_limit')
    assert_raises(Faraday::ConnectionFailed) { conn.get('/search/issues?q=z') }
    assert_equal(1, conn.get('/rate_limit').body['resources']['search']['remaining'])
  end

  def test_search_remaining_absent_when_payload_lacks_resources
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=z')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/search/issues?q=z')
    response = conn.get('/rate_limit')
    refute(response.body.key?('resources'), 'must not invent a resources key when upstream did not return one')
    assert_equal(4999, response.body['rate']['remaining'])
  end

  def test_decrement_applies_when_body_is_a_json_string
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=z')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
    conn =
      Faraday.new(url: 'https://api.github.com') do |f|
        f.use(Fbe::Middleware::RateLimit)
        f.adapter(:net_http)
      end
    conn.get('/rate_limit')
    conn.get('/search/issues?q=z')
    response = conn.get('/rate_limit')
    assert_kind_of(String, response.body, 'body must remain a String when no JSON parser middleware is installed')
    parsed = JSON.parse(response.body)
    assert_equal(29, parsed['resources']['search']['remaining'])
    assert_equal(4999, parsed['rate']['remaining'])
  end

  def test_concurrent_non_rate_limit_requests_do_not_lose_decrements
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 10_000, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 10_000, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 1_000, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login":"x"}', headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=z')
      .to_return(status: 200, body: '{"items":[]}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    conn.get('/rate_limit')
    threads =
      Array.new(10) do
        Thread.new do
          4.times do
            conn.get('/user')
            conn.get('/search/issues?q=z')
          end
        end
      end
    threads.each(&:join)
    response = conn.get('/rate_limit')
    assert_equal(10_000 - 40, response.body['rate']['remaining'])
    assert_equal(1_000 - 40, response.body['resources']['search']['remaining'])
  end

  def test_concurrent_rate_limit_requests_refresh_once
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    threads = Array.new(20) { Thread.new { conn.get('/rate_limit') } }
    threads.each(&:join)
    assert_requested(:get, 'https://api.github.com/rate_limit', times: 1)
  end

  def test_sends_request_while_rate_limit_request_is_in_flight
    entered = Queue.new
    gate = Queue.new
    stub_request(:get, 'https://api.github.com/rate_limit').to_return do
      entered << true
      gate.pop(timeout: 5)
      { status: 200, body: '{"rate":{"remaining":4999}}', headers: { 'Content-Type' => 'application/json' } }
    end
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login":"x"}', headers: { 'Content-Type' => 'application/json' })
    conn = create_connection
    refresh = Thread.new { conn.get('/rate_limit') }
    entered.pop(timeout: 5)
    call = Thread.new { conn.get('/user') }
    done = call.join(2)
    gate << true
    refresh.join(5)
    call.join(5)
    refute_nil(done, 'ordinary request did not go out while the rate_limit request was in flight')
  end

  def test_answers_remaining_while_rate_limit_request_is_in_flight
    tracker = {}
    entered = Queue.new
    gate = Queue.new
    stub_request(:get, 'https://api.github.com/rate_limit').to_return do
      entered << true
      gate.pop(timeout: 5)
      { status: 200, body: '{"rate":{"remaining":4999}}', headers: { 'Content-Type' => 'application/json' } }
    end
    conn = create_connection(tracker)
    refresh = Thread.new { conn.get('/rate_limit') }
    entered.pop(timeout: 5)
    query = Thread.new { tracker[:rate_limit].remaining }
    done = query.join(2)
    gate << true
    refresh.join(5)
    query.join(5)
    refute_nil(done, 'remaining count was not answered while the rate_limit request was in flight')
  end

  def test_syncs_core_remaining_from_response_header
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user')
      .to_return(
        status: 200, body: '{"login":"x"}', headers: {
          'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '4900'
        }
      )
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/user')
    response = conn.get('/rate_limit')
    assert_equal(4900, response.body['rate']['remaining'])
  end

  def test_raises_remaining_after_quota_reset
    payload = { 'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 } }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/user').to_return(
      { status: 200, body: '{}', headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '3' } },
      { status: 200, body: '{}', headers: { 'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '5000' } }
    )
    tracker = {}
    conn = create_connection(tracker)
    conn.get('/rate_limit')
    conn.get('/user')
    assert_equal(3, tracker[:rate_limit].remaining)
    conn.get('/user')
    assert_equal(5000, tracker[:rate_limit].remaining)
  end

  def test_syncs_search_remaining_from_response_header
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, 'https://api.github.com/search/issues?q=s')
      .to_return(
        status: 200, body: '{"items":[]}', headers: {
          'Content-Type' => 'application/json', 'X-RateLimit-Remaining' => '25'
        }
      )
    conn = create_connection
    conn.get('/rate_limit')
    conn.get('/search/issues?q=s')
    response = conn.get('/rate_limit')
    assert_equal(25, response.body['resources']['search']['remaining'])
  end

  def test_cached_body_is_not_leaked_to_callers
    payload = {
      'rate' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
      'resources' => {
        'core' => { 'limit' => 5000, 'remaining' => 4999, 'reset' => 1_672_531_200 },
        'search' => { 'limit' => 30, 'remaining' => 30, 'reset' => 1_672_531_200 }
      }
    }
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(status: 200, body: payload.to_json, headers: { 'Content-Type' => 'application/json' })
      .times(1)
    stub_request(:get, 'https://api.github.com/user')
      .to_return(status: 200, body: '{"login":"x"}', headers: { 'Content-Type' => 'application/json' })
      .times(2)
    conn = create_connection
    conn.get('/rate_limit')
    first = conn.get('/rate_limit')
    first.body['rate']['remaining'] = 0
    first.body['resources']['search']['remaining'] = 0
    conn.get('/user')
    conn.get('/user')
    second = conn.get('/rate_limit')
    refute_equal(
      0, second.body['rate']['remaining'],
      'mutating the body of an earlier cached response must not corrupt subsequent reads'
    )
    assert_equal(4997, second.body['rate']['remaining'])
    assert_equal(30, second.body['resources']['search']['remaining'])
  end

  def test_retries_a_failed_refresh_without_another_user_request
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(body: '{}', headers: { 'X-RateLimit-Remaining' => '200' })
      .then.to_raise(Faraday::ConnectionFailed.new('refresh unavailable'))
      .then.to_return(body: '{}', headers: { 'X-RateLimit-Remaining' => '42' })
    stub_request(:get, 'https://api.github.com/user').to_return(body: '{}')
    conn = create_connection
    conn.get('/rate_limit')
    100.times { conn.get('/user') }
    assert_raises(Faraday::ConnectionFailed) { conn.get('/rate_limit') }
    assert_equal('42', conn.get('/rate_limit').headers['x-ratelimit-remaining'])
  end

  def test_does_not_undo_a_request_in_an_already_refreshed_window
    quota = stub_request(:get, 'https://api.github.com/rate_limit').to_return(body: '{}')
    stub_request(:get, 'https://api.github.com/user').to_return(body: '{}')
    conn = create_connection
    conn.get('/rate_limit')
    99.times { conn.get('/user') }
    stub_request(:get, 'https://api.github.com/failing').to_return do
      conn.get('/rate_limit')
      raise(Faraday::ConnectionFailed, 'the in-flight request failed after the refresh')
    end
    assert_raises(Faraday::ConnectionFailed) { conn.get('/failing') }
    100.times { conn.get('/user') }
    conn.get('/rate_limit')
    assert_requested(quota, times: 3)
  end

  def test_accepts_an_adapter_response_with_nil_headers
    app =
      lambda do |env|
        env.status = 200
        env.response_headers = nil
        Faraday::Response.new(env)
      end
    middleware = Fbe::Middleware::RateLimit.new(app)
    env = Faraday::Env.from(method: :get, url: URI('https://api.github.com/user'))
    assert_equal(200, middleware.call(env).status)
  end

  def test_cached_reply_keeps_current_request_headers_and_preserves_original_quota_header
    stub_request(:get, 'https://api.github.com/rate_limit')
      .to_return(body: '{}', headers: { 'X-RateLimit-Remaining' => '300' })
    stub_request(:get, 'https://api.github.com/user').to_return(body: '{}')
    conn = create_connection
    original = conn.get('/rate_limit') { |req| req.headers['X-Request-Id'] = 'initial' }
    conn.get('/user')
    served = conn.get('/rate_limit') { |req| req.headers['X-Request-Id'] = 'cached' }
    assert_equal(
      %w[initial cached 300 299],
      [
        original.env.request_headers['X-Request-Id'], served.env.request_headers['X-Request-Id'],
        original.headers['x-ratelimit-remaining'], served.headers['x-ratelimit-remaining']
      ]
    )
  end

  def test_cached_core_response_gets_the_current_count_without_mutating_cached_headers
    headers = { 'x-ratelimit-remaining' => '0', 'etag' => 'page-version' }.freeze
    rate = cached_rate_limit(headers)
    response = rate.call(request_env('/user'))
    assert_equal({ 'x-ratelimit-remaining' => '4999', 'etag' => 'page-version' }, response.headers)
    assert_equal([4999, 30], [rate.remaining, rate.remaining(:search)])
    assert_equal('0', headers['x-ratelimit-remaining'])
  end

  def test_cached_search_response_uses_the_search_count
    rate = cached_rate_limit({ 'x-ratelimit-remaining' => '0' })
    response = rate.call(request_env('/search/issues'))
    assert_equal('29', response.headers['x-ratelimit-remaining'])
    assert_equal(29, rate.remaining(:search))
    assert_equal(5000, rate.remaining)
  end

  def test_cached_response_preserves_its_header_when_the_resource_count_is_unknown
    [['/user', nil, 30, :core], ['/search/issues', 5000, nil, :search]].each do |path, core, search, resource|
      rate = cached_rate_limit({ 'x-ratelimit-remaining' => '0' }, core:, search:)
      response = rate.call(request_env(path))
      assert_equal('0', response.headers['x-ratelimit-remaining'])
      assert_nil(rate.remaining(resource))
    end
  end

  def test_cached_response_without_headers_keeps_the_tracked_count
    rate = cached_rate_limit(nil)
    response = rate.call(request_env('/user'))
    assert_nil(response.env.response_headers)
    assert_equal(4999, rate.remaining)
  end

  def test_cached_response_does_not_raise_an_exhausted_count
    rate = cached_rate_limit({ 'x-ratelimit-remaining' => '5000' }, core: 0)
    response = rate.call(request_env('/user'))
    assert_equal('0', response.headers['x-ratelimit-remaining'])
    assert_equal(0, rate.remaining)
  end

  def test_real_zero_remaining_is_still_authoritative
    %i[miss valid].each do |status|
      rate = cached_rate_limit({ 'x-ratelimit-remaining' => '0' }, trace: [status])
      response = rate.call(request_env('/user'))
      assert_equal('0', response.headers['x-ratelimit-remaining'])
      assert_equal(0, rate.remaining)
    end
  end

  private

  def cached_rate_limit(headers, core: 5000, search: 30, trace: [:fresh])
    app =
      lambda do |env|
        if env.url.path == '/rate_limit'
          env.body = { 'rate' => { 'remaining' => core }, 'resources' => { 'search' => { 'remaining' => search } } }
          env.response_headers = {}
        else
          env.response_headers = headers
          env[:http_cache_trace] = trace
        end
        Faraday::Response.new(env)
      end
    rate = Fbe::Middleware::RateLimit.new(app)
    rate.call(request_env('/rate_limit'))
    rate
  end

  def request_env(path)
    Faraday::Env.from({ method: :get, url: URI("https://api.github.com#{path}"), status: 200 })
  end

  def create_connection(tracker = nil)
    Faraday.new(url: 'https://api.github.com') do |f|
      f.use(Fbe::Middleware::RateLimit, tracker)
      f.response(:json)
      f.adapter(:net_http)
    end
  end
end
