# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/github_graph'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestGitHubGraph < Fbe::Test
  def test_simple_use
    WebMock.disable_net_connect!
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    graph = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    assert_instance_of(Fbe::Graph::Fake, graph)
  end

  def test_creates_real_graph_when_not_testing
    WebMock.disable_net_connect!
    global = {}
    options = Judges::Options.new({ 'github_token' => 'x' })
    graph = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    assert_instance_of(Fbe::Graph, graph)
  end

  def test_prefers_fake_over_token_when_testing
    WebMock.disable_net_connect!
    options = Judges::Options.new({ 'testing' => true, 'github_token' => 'x' })
    graph = Fbe.github_graph(options:, loog: Loog::NULL, global: {})
    assert_instance_of(Fbe::Graph::Fake, graph)
  end

  def test_memoizes_graph_inside_one_global
    WebMock.disable_net_connect!
    global = {}
    options = Judges::Options.new({ 'testing' => true })
    graph = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    assert_same(graph, Fbe.github_graph(options:, loog: Loog::NULL, global:))
  end

  def test_builds_own_graph_for_every_global
    WebMock.disable_net_connect!
    options = Judges::Options.new({ 'testing' => true })
    graph = Fbe.github_graph(options:, loog: Loog::NULL, global: {})
    refute_same(graph, Fbe.github_graph(options:, loog: Loog::NULL, global: {}))
  end

  def test_selects_fake_only_for_truthy_testing
    fake = Fbe::Graph::Fake
    graph = ->(value) { Fbe.github_graph(options: Judges::Options.new({ 'testing' => value }), loog: Loog::NULL, global: {}) }
    assert_kind_of(fake, graph.call(true))
    assert_kind_of(fake, graph.call('true'))
    refute_kind_of(fake, graph.call(false))
    refute_kind_of(fake, graph.call('false'))
  end

  def test_raises_on_unrecognized_testing_value
    assert_raises(Fbe::Error) do
      Fbe.github_graph(options: Judges::Options.new({ 'testing' => 42 }), loog: Loog::NULL, global: {})
    end
  end

  def test_raises_when_graphql_response_carries_errors
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = [{ 'message' => "Could not resolve to a Repository with the name 'x/y'", 'path' => ['repository'] }]
    GraphQL::Client::Errors.normalize_error_paths({ 'repository' => nil }, raw)
    data = Object.new
    data.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw, ['data']) }
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { data }
    fake_client = Object.new
    fake_client.define_singleton_method(:parse) { |q| q }
    fake_client.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake_client }
    e = assert_raises(Fbe::Error) { graph.query('{ viewer { login } }') }
    assert_match(/Could not resolve to a Repository/, e.message)
  end

  def test_raises_when_graphql_response_carries_pathless_errors
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = [{ 'message' => 'Syntax Error: Unexpected Name "viewr"' }]
    GraphQL::Client::Errors.normalize_error_paths(nil, raw)
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { nil }
    fake_client = Object.new
    fake_client.define_singleton_method(:parse) { |q| q }
    fake_client.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake_client }
    e = assert_raises(Fbe::Error) { graph.query('{ viewr { login } }') }
    assert_match(/Syntax Error/, e.message)
  end

  def test_raises_when_a_whole_batch_fails
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = [{ 'message' => 'API rate limit exceeded' }]
    GraphQL::Client::Errors.normalize_error_paths(nil, raw)
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { nil }
    fake_client = Object.new
    fake_client.define_singleton_method(:parse) { |q| q }
    fake_client.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake_client }
    e = assert_raises(Fbe::Error) { graph.total_commits(repos: [%w[foo bar main], %w[baz qux master]]) }
    assert_match(/rate limit/, e.message)
  end

  def test_returns_data_when_graphql_response_carries_no_errors
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = []
    data = Object.new
    data.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw, ['data']) }
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { data }
    fake_client = Object.new
    fake_client.define_singleton_method(:parse) { |q| q }
    fake_client.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake_client }
    assert_same(data, graph.query('{ viewer { login } }'))
  end

  def test_raises_when_path_scoped_error_comes_with_partial_data
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = [{ 'message' => "Could not resolve to a Repository with the name 'x/\u00fc'", 'path' => ['repo_1'] }]
    GraphQL::Client::Errors.normalize_error_paths({ 'repo_0' => { 'id' => 'a' }, 'repo_1' => nil }, raw)
    data = Object.new
    data.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw, ['data']) }
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { data }
    fake = Object.new
    fake.define_singleton_method(:parse) { |q| q }
    fake.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake }
    assert_raises(Fbe::Error) { graph.query('{ repo_0 { id } repo_1 { id } }') }
  end

  def test_raises_when_top_level_and_path_scoped_errors_are_both_present
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    raw = [
      { 'message' => 'Rate limit exceeded' },
      { 'message' => 'Could not resolve to a Repository', 'path' => ['repository'] }
    ]
    GraphQL::Client::Errors.normalize_error_paths({ 'repository' => nil }, raw)
    data = Object.new
    data.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw, ['data']) }
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new(raw) }
    response.define_singleton_method(:data) { data }
    fake = Object.new
    fake.define_singleton_method(:parse) { |q| q }
    fake.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake }
    e = assert_raises(Fbe::Error) { graph.query('{ repository(owner: "x", name: "y") { id } }') }
    assert_match(/Rate limit exceeded/, e.message)
  end

  def test_dont_raise_when_data_is_null_and_nothing_failed
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'x')
    response = Object.new
    response.define_singleton_method(:errors) { GraphQL::Client::Errors.new([]) }
    response.define_singleton_method(:data) { nil }
    fake = Object.new
    fake.define_singleton_method(:parse) { |q| q }
    fake.define_singleton_method(:query) { |_parsed| response }
    graph.define_singleton_method(:client) { fake }
    assert_nil(graph.query('{ viewer { login } }'))
  end

  def test_simple_use_graph
    skip("it's a live test, run it manually if you need it")
    WebMock.allow_net_connect!
    client = Fbe::Graph.new(token: ENV.fetch('GITHUB_TOKEN', nil))
    result = client.query(
      <<~GRAPHQL
        query {
          viewer {
              login
          }
        }
      GRAPHQL
    )
    refute_empty(result.viewer.login)
  end

  def test_fake_query_raises_instead_of_returning_wrong_shape
    fake = Fbe::Graph::Fake.new
    assert_raises(Fbe::Error) { fake.query('{ viewer { login } }') }
  end

  def test_use_with_global_variables
    WebMock.disable_net_connect!
    $global = {}
    $options = Judges::Options.new({ 'testing' => true })
    $loog = Loog::NULL
    Fbe.github_graph
    $global = nil
    $options = nil
    $loog = nil
  end

  def test_clears_global_variables_after_use_with_global_variables
    test_use_with_global_variables
    assert_nil($global)
    assert_nil($options)
    assert_nil($loog)
  end

  def test_memoizes_graph_across_calls_with_global_variables
    WebMock.disable_net_connect!
    $global = {}
    $options = Judges::Options.new({ 'testing' => true })
    $loog = Loog::NULL
    graph = Fbe.github_graph
    again = Fbe.github_graph
    $global = nil
    $options = nil
    $loog = nil
    assert_same(graph, again)
  end

  def test_with_broken_token
    skip("it's a live test, run it manually if you need it")
    WebMock.allow_net_connect!
    global = {}
    options = Judges::Options.new({ 'github_token' => 'incorrect-value' })
    assert_raises(StandardError) { Fbe.github_graph(loog: Loog::NULL, global:, options:) }
  end

  def test_review_thread_owner_must_match_the_requested_pull
    graph = Fbe::Graph::Fake.new
    fixture = graph.resolved_conversations('zerocracy', 'baza', 172)
    assert_equal(['PRRT_kwDOK2_4A85BHZAR'], fixture.map { |thread| thread.fetch('id') })
    assert_empty(graph.resolved_conversations('zerocracy', 'baza', 173))
    assert_empty(graph.resolved_conversations('zerocracy', 'other', 172))
    assert_empty(graph.resolved_conversations('zerocracy', nil, 172))
  end

  def test_gets_resolved_conversations
    skip("it's a live test, run it manually if you need it")
    WebMock.allow_net_connect!
    global = {}
    options = Judges::Options.new
    g = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    result = g.resolved_conversations('zerocracy', 'baza', 172)
    assert_equal(1, result.count)
    result = g.resolved_conversations('zerocracy', 'baza', 0)
    assert_instance_of(Array, result)
    assert_equal(0, result.count)
    result = g.resolved_conversations('zerocracy1', 'baza', 0)
    assert_instance_of(Array, result)
    assert_equal(0, result.count)
    result = g.resolved_conversations('zerocracy', 'baza1', 0)
    assert_instance_of(Array, result)
    assert_equal(0, result.count)
  end

  def test_gets_resolved_conversations_via_http
    skip('This test does not work, because the JSON returned is not a valid response from GraphQL')
    WebMock.disallow_net_connect!
    global = {}
    options = Judges::Options.new
    g = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    stub_request(:post, 'https://api.github.com/graphql').to_return(
      body: JSON.pretty_generate({ data: { repository: { name: 'foo' } } })
    )
    result = g.resolved_conversations('foo', 'bar', 42)
    assert_equal(1, result.count)
  end

  def test_paginates_review_threads_and_comments
    pages = [
      {
        'repository' => {
          'pullRequest' => {
            'reviewThreads' => {
              'nodes' => [
                {
                  'id' => 'T1', 'isResolved' => true,
                  'comments' => {
                    'nodes' => [{ 'id' => 'C1' }],
                    'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 'c1' }
                  }
                }
              ],
              'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 't1' }
            }
          }
        }
      },
      {
        'repository' => {
          'pullRequest' => {
            'reviewThreads' => {
              'nodes' => [
                {
                  'id' => 'T2', 'isResolved' => false,
                  'comments' => { 'nodes' => [], 'pageInfo' => { 'hasNextPage' => false } }
                }
              ],
              'pageInfo' => { 'hasNextPage' => false }
            }
          }
        }
      },
      {
        'node' => {
          'comments' => {
            'nodes' => [{ 'id' => 'C2' }],
            'pageInfo' => { 'hasNextPage' => false, 'endCursor' => 'c2' }
          }
        }
      }
    ]
    g = Fbe::Graph.new(token: 'fake')
    threads =
      g.stub(:query, ->(_q) { pages.shift }) do
        g.resolved_conversations('foo', 'bar', 42)
      end
    assert_equal(1, threads.count)
    assert_equal(%w[C1 C2], threads.first['comments']['nodes'].map { |c| c['id'] })
  end

  def test_reads_more_comments_of_a_frozen_thread
    thread = {
      'id' => 'T1', 'isResolved' => true,
      'comments' => {
        'nodes' => [{ 'id' => 'C1' }.freeze].freeze,
        'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 'c1' }.freeze
      }.freeze
    }.freeze
    pages = [
      {
        'repository' => {
          'pullRequest' => {
            'reviewThreads' => {
              'nodes' => [thread].freeze,
              'pageInfo' => {}.freeze
            }
          }
        }
      },
      { 'node' => { 'comments' => { 'nodes' => [{ 'id' => 'C2' }], 'pageInfo' => { 'hasNextPage' => false } } } }
    ]
    g = Fbe::Graph.new(token: 'fake')
    threads = g.stub(:query, ->(_q) { pages.shift }) { g.resolved_conversations('foo', 'bar', 42) }
    assert_equal(%w[C1 C2], threads.first['comments']['nodes'].map { |c| c['id'] }, 'GraphQL answers are frozen')
  end

  def test_quotes_a_branch_name_that_carries_a_quote
    g = Fbe::Graph.new(token: 'fake')
    history = Struct.new(:history).new(Struct.new(:total_count).new(7))
    answer = Object.new
    answer.define_singleton_method(:repo_0) { Struct.new(:ref).new(Struct.new(:target).new(history)) } # rubocop:disable Naming/VariableNumber
    seen = nil
    catcher =
      lambda do |q|
        seen = q
        answer
      end
    g.stub(:query, catcher) { g.total_commits('foo', 'bar', 'feature/"quoted"') }
    assert_includes(seen, 'qualifiedName: "feature/\"quoted\""')
  end

  def test_does_not_count_unresolved_conversations
    skip("it's a live test, run it manually if you need it")
    WebMock.allow_net_connect!
    g = Fbe.github_graph(options: Judges::Options.new, loog: Loog::NULL, global: {})
    result = g.resolved_conversations('zerocracy', 'judges-action', 296)
    assert_equal(0, result.count)
  end

  def test_gets_total_commits_of_repo
    skip("it's a live test, run it manually if you need it")
    WebMock.allow_net_connect!
    global = {}
    options = Judges::Options.new
    g = Fbe.github_graph(options:, loog: Loog::NULL, global:)
    result = g.total_commits('zerocracy', 'baza.rb', 'master')
    assert_predicate(result, :positive?)
    g.total_commits(
      repos: [
        %w[zerocracy fbe master],
        %w[zerocracy judges-action master]
      ]
    ).each do |h|
      h = h.transform_keys(&:to_sym)
      assert_pattern do
        h => {
          owner: String,
          name: String,
          branch: String,
          total_commits: 1..
        }
      end
    end
  end

  def test_get_fake_empty_conversations
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    result = graph.resolved_conversations(nil, 'baza', 172)
    assert_empty(result)
  end

  def test_get_fake_conversations
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    result = graph.resolved_conversations('zerocracy', 'baza', 172)
    assert_equal(1, result.count)
  end

  def test_fake_conversation_authors_match_selected_fields
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    comments = graph.resolved_conversations('zerocracy', 'baza', 172).first['comments']['nodes']
    assert_equal([{ 'login' => 'reviewer' }, { 'login' => 'programmer' }], comments.map { |c| c['author'] })
  end

  def test_fake_conversation_comments_include_pagination
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    comments = graph.resolved_conversations('zerocracy', 'baza', 172).first['comments']
    assert_equal({ 'endCursor' => 'Y3Vyc29yOnYyOpHOZd8k6Q==', 'hasNextPage' => false }, comments['pageInfo'])
  end

  def test_total_issues_and_pulls
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    result = graph.total_issues_and_pulls('zerocracy', 'fbe')
    refute_empty(result)
    assert_equal(23, result['issues'])
    assert_equal(19, result['pulls'])
  end

  def test_fake_total_commits
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    assert_equal(1484, graph.total_commits('zerocracy', 'fbe', 'master'))
    graph.total_commits(
      repos: [
        %w[zerocracy fbe master],
        %w[zerocracy judges-action master]
      ]
    ).each do |h|
      h = h.transform_keys(&:to_sym)
      assert_pattern do
        h => {
          owner: String,
          name: String,
          branch: String,
          total_commits: 1484
        }
      end
    end
  end

  def test_fake_issue_type_event
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    assert_nil(graph.issue_type_event('wrong_id'))
    added = graph.issue_type_event('ITAE_examplevq862Ga8lzwAAAAQZanzv')
    assert_equal('IssueTypeAddedEvent', added['type'])
    assert_equal(Time.parse('2025-05-11 18:17:16 UTC'), added['created_at'])
    assert_equal('Bug', added.dig('issue_type', 'name'))
    assert_nil(added['prev_issue_type'])
    assert_equal(526_301, added.dig('actor', 'id'))
    assert_equal('yegor256', added.dig('actor', 'login'))
    changed = graph.issue_type_event('ITCE_examplevq862Ga8lzwAAAAQZbq9S')
    assert_equal('IssueTypeChangedEvent', changed['type'])
    assert_equal(Time.parse('2025-05-11 20:23:13 UTC'), changed['created_at'])
    assert_equal('Task', changed.dig('issue_type', 'name'))
    assert_equal('Bug', changed.dig('prev_issue_type', 'name'))
    assert_equal(526_301, changed.dig('actor', 'id'))
    assert_equal('yegor256', changed.dig('actor', 'login'))
    removed = graph.issue_type_event('ITRE_examplevq862Ga8lzwAAAAQcqceV')
    assert_equal('IssueTypeRemovedEvent', removed['type'])
    assert_equal(Time.parse('2025-05-11 22:09:42 UTC'), removed['created_at'])
    assert_equal('Feature', removed.dig('issue_type', 'name'))
    assert_nil(removed['prev_issue_type'])
    assert_equal(526_301, removed.dig('actor', 'id'))
    assert_equal('yegor256', removed.dig('actor', 'login'))
  end

  def test_graph_pull_window_uses_the_reviews_in_its_own_fixtures
    graph = Fbe::Graph::Fake.new
    since = Time.utc(2025, 10, 3)
    found = graph.pull_requests_with_reviews('foo', 'bar', since)['pulls_with_reviews']
    assert_equal([5, 21], found.map { |pull| pull['number'] })
    empty = graph.pull_requests_with_reviews('foo', 'bar', Time.utc(2026, 1, 1))
    assert_empty(empty['pulls_with_reviews'])
  end

  def test_fake_pull_requests_with_reviews
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.pull_requests_with_reviews('foo', 'foo', Time.parse('2025-08-01T18:00:00Z'), cursor: nil)
    h = h.transform_keys(&:to_sym)
    assert_pattern do
      h => {
        pulls_with_reviews: Array,
        has_next_page: TrueClass | FalseClass,
        next_cursor: String
      }
    end
  end

  def test_pull_requests_with_reviews_when_repository_is_missing
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      { 'errors' => [{ 'message' => 'Could not resolve to a Repository' }] }
    end
    error =
      assert_raises(Fbe::Error) do
        graph.pull_requests_with_reviews('bad-owner', 'bad-repo', Time.parse('2025-08-01T18:00:00Z'))
      end
    assert_includes(error.message, 'bad-owner/bad-repo')
  end

  def test_pull_request_reviews_when_repository_is_missing
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      { 'errors' => [{ 'message' => 'Could not resolve to a Repository' }] }
    end
    error =
      assert_raises(Fbe::Error) do
        graph.pull_request_reviews('bad-owner', 'bad-repo', pulls: [[1, nil]])
      end
    assert_includes(error.message, 'bad-owner/bad-repo')
  end

  def test_pull_request_reviews_when_repository_is_null
    WebMock.disable_net_connect!
    seed = Random.new_seed
    owner = "\u00fc-#{Random.new(seed).rand(1_000_000).to_s(36)}"
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => nil }
    end
    error =
      assert_raises(Fbe::Error) do
        graph.pull_request_reviews(owner, 'bar', pulls: [[7, nil]])
      end
    assert_includes(error.message, "#{owner}/bar", "error does not name the repository, seed #{seed}")
  end

  def test_pull_request_reviews_dont_raise_when_repository_has_no_pulls
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => {} }
    end
    assert_empty(graph.pull_request_reviews('foo', 'bar', pulls: [[7, nil]]))
  end

  def test_fake_pull_request_reviews
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    pulls = graph.pull_request_reviews('foo', 'foo', pulls: [[2, nil], [5, nil], [21, nil]])
    pulls.each do |pull|
      pull = pull.transform_keys(&:to_sym)
      assert_pattern do
        pull => {
          id: String,
          number: Integer,
          reviews: Array,
          reviews_has_next_page: TrueClass | FalseClass,
          reviews_next_cursor: String
        }
      end
    end
  end

  def test_fake_total_commits_pushed
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.total_commits_pushed('foo', 'foo', Time.parse('2025-12-11T15:00:00Z'))
    h = h.transform_keys(&:to_sym)
    assert_pattern do
      h => {
        commits: 29,
        hoc: 1857
      }
    end
  end

  def test_fake_total_issues_created
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.total_issues_created(
      'foo', 'foo', Time.parse('2025-12-12T15:00:00Z'), Time.parse('2025-12-13T15:00:00Z')
    )
    h = h.transform_keys(&:to_sym)
    assert_pattern do
      h => {
        issues: 17,
        pulls: 8
      }
    end
  end

  def test_fake_total_releases_published
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.total_releases_published('foo', 'foo', Time.parse('2025-12-16T15:00:00Z'))
    h = h.transform_keys(&:to_sym)
    assert_pattern do
      h => {
        releases: 7
      }
    end
  end

  # rubocop:disable Naming/VariableNumber, Elegant/GoodVariableName
  def test_real_total_commits
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      obj = Object.new
      history_mock = Object.new
      history_mock.define_singleton_method(:total_count) { 42 }
      target_mock = Object.new
      target_mock.define_singleton_method(:history) { history_mock }
      ref_obj = Object.new
      ref_obj.define_singleton_method(:target) { target_mock }
      repo_zero = Object.new
      repo_zero.define_singleton_method(:ref) { ref_obj }
      obj.define_singleton_method(:repo_0) { repo_zero }
      obj
    end
    assert_equal(42, graph.total_commits('foo', 'bar', 'main'))
  end

  def test_real_total_commits_raises_when_repo_not_found
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      obj = Object.new
      repo_zero = Object.new
      repo_zero.define_singleton_method(:ref) { nil }
      obj.define_singleton_method(:repo_0) { repo_zero }
      obj
    end
    assert_raises(Fbe::Error) { graph.total_commits('foo', 'bar', 'main') }
  end

  def stub_repo_entry(count)
    history = Object.new
    history.define_singleton_method(:total_count) { count }
    target = Object.new
    target.define_singleton_method(:history) { history }
    ref = Object.new
    ref.define_singleton_method(:target) { target }
    repo = Object.new
    repo.define_singleton_method(:ref) { ref }
    repo
  end

  def stub_batch_data(entries, failed: {})
    obj = Object.new
    entries.each { |alias_name, repo| obj.define_singleton_method(alias_name) { repo } }
    errors = Object.new
    errors.define_singleton_method(:messages) { failed }
    obj.define_singleton_method(:errors) { errors }
    obj
  end

  def test_real_total_commits_with_repos_array
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    data = stub_batch_data({ repo_0: stub_repo_entry(10), repo_1: stub_repo_entry(20) }) # rubocop:disable Naming/VariableNumber
    graph.define_singleton_method(:query_with_partial_data) { |_qry| data }
    result = graph.total_commits(repos: [%w[foo bar main], %w[baz qux master]])
    assert_equal(2, result.size)
    assert_equal(10, result[0]['total_commits'])
    assert_equal(20, result[1]['total_commits'])
  end

  def test_total_commits_with_repos_array_skips_a_repo_with_a_batch_error
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    data = stub_batch_data(
      { repo_0: stub_repo_entry(10) }, # rubocop:disable Naming/VariableNumber
      failed: { 'repo_1' => ["Could not resolve to a Repository with the name 'zerocracy/gone'"] }
    )
    graph.define_singleton_method(:query_with_partial_data) { |_qry| data }
    result = graph.total_commits(repos: [%w[foo bar main], %w[zerocracy gone master]])
    assert_equal(1, result.size)
    assert_equal('foo', result[0]['owner'])
    assert_equal(10, result[0]['total_commits'])
  end

  def test_total_commits_skips_a_repo_whose_branch_is_missing
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    gone = Object.new
    gone.define_singleton_method(:ref) { nil }
    data = stub_batch_data({ repo_0: stub_repo_entry(10), repo_1: gone })
    graph.define_singleton_method(:query_with_partial_data) { |_qry| data }
    result = graph.total_commits(repos: [%w[foo bar main], %w[baz qux absent]])
    assert_equal([10], result.map { |r| r['total_commits'] })
  end

  # rubocop:enable Naming/VariableNumber, Elegant/GoodVariableName

  def test_total_commits_checks_its_arguments
    WebMock.disable_net_connect!
    [Fbe::Graph.new(token: 'test'), Fbe::Graph::Fake.new].each do |graph|
      assert_equal('Need owner, name and branch or repos', assert_raises(Fbe::Error) { graph.total_commits }.message)
      assert_equal(
        'Owner, name and branch is required', assert_raises(Fbe::Error) { graph.total_commits('foo') }.message
      )
      assert_equal('Repos list cannot be empty', assert_raises(Fbe::Error) { graph.total_commits(repos: []) }.message)
    end
    assert_equal(
      'Need only owner, name and branch or repos',
      assert_raises(Fbe::Error) do
        Fbe::Graph.new(token: 'test').total_commits('foo', 'bar', 'main', repos: [%w[foo bar main]])
      end.message
    )
  end

  def test_real_total_issues_and_pulls
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => { 'issues' => { 'totalCount' => 7 }, 'pullRequests' => { 'totalCount' => 3 } } }
    end
    result = graph.total_issues_and_pulls('foo', 'bar')
    assert_equal(7, result['issues'])
    assert_equal(3, result['pulls'])
  end

  def test_real_total_issues_and_pulls_defaults_to_zero
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => {} }
    end
    result = graph.total_issues_and_pulls('foo', 'bar')
    assert_equal(0, result['issues'])
    assert_equal(0, result['pulls'])
  end

  def test_real_total_issues_and_pulls_raises_when_repo_not_found
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => nil }
    end
    err = assert_raises(Fbe::Error) { graph.total_issues_and_pulls('foo', 'bar') }
    assert_equal("Repository 'foo/bar' not found", err.message)
  end

  def test_real_resolved_conversations
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pullRequest' => {
            'reviewThreads' => {
              'nodes' => [
                { 'id' => 't1', 'isResolved' => true, 'comments' => { 'nodes' => [] } },
                { 'id' => 't2', 'isResolved' => false, 'comments' => { 'nodes' => [] } }
              ]
            }
          }
        }
      }
    end
    result = graph.resolved_conversations('foo', 'bar', 42)
    assert_equal(1, result.size)
    assert_equal('t1', result[0]['id'])
  end

  def test_real_resolved_conversations_returns_empty_when_no_nodes
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => { 'pullRequest' => { 'reviewThreads' => { 'nodes' => nil } } } }
    end
    assert_empty(graph.resolved_conversations('foo', 'bar', 42))
  end

  def test_real_issue_type_event_added
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'node' => {
          '__typename' => 'IssueTypeAddedEvent',
          'createdAt' => '2025-05-11T18:17:16Z',
          'issueType' => { 'id' => 'it1', 'name' => 'Bug', 'description' => 'A bug' },
          'actor' => {
            '__typename' => 'User',
            'login' => 'yegor256',
            'databaseId' => 526_301,
            'name' => 'Yegor',
            'email' => 'yegor@test.com'
          }
        }
      }
    end
    result = graph.issue_type_event('some_id')
    assert_equal('IssueTypeAddedEvent', result['type'])
    assert_equal('Bug', result.dig('issue_type', 'name'))
    assert_nil(result['prev_issue_type'])
  end

  def test_real_issue_type_event_changed
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'node' => {
          '__typename' => 'IssueTypeChangedEvent',
          'createdAt' => '2025-05-11T20:23:13Z',
          'issueType' => { 'id' => 'it2', 'name' => 'Task', 'description' => 'A task' },
          'prevIssueType' => { 'id' => 'it1', 'name' => 'Bug', 'description' => 'A bug' },
          'actor' => {
            '__typename' => 'User',
            'login' => 'yegor256',
            'databaseId' => 526_301,
            'name' => 'Yegor',
            'email' => 'yegor@test.com'
          }
        }
      }
    end
    result = graph.issue_type_event('some_id')
    assert_equal('IssueTypeChangedEvent', result['type'])
    assert_equal('Task', result.dig('issue_type', 'name'))
    assert_equal('Bug', result.dig('prev_issue_type', 'name'))
  end

  def test_real_issue_type_event_returns_nil_for_unknown
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'node' => nil }
    end
    assert_nil(graph.issue_type_event('unknown'))
  end

  def test_real_total_commits_pushed
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'defaultBranchRef' => {
            'target' => {
              'history' => {
                'totalCount' => 5,
                'nodes' => [
                  { 'oid' => 'abc', 'parents' => { 'totalCount' => 1 }, 'additions' => 100, 'deletions' => 10 },
                  { 'oid' => 'def', 'parents' => { 'totalCount' => 2 }, 'additions' => 50, 'deletions' => 5 }
                ],
                'pageInfo' => { 'endCursor' => nil, 'hasNextPage' => false }
              }
            }
          }
        }
      }
    end
    result = graph.total_commits_pushed('foo', 'bar', Time.parse('2025-01-01'))
    assert_equal(5, result['commits'])
    assert_equal(165, result['hoc'])
  end

  def test_real_total_commits_pushed_returns_zero_for_repo_without_default_branch
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => { 'defaultBranchRef' => nil } }
    end
    result = graph.total_commits_pushed('foo', 'bar', Time.parse('2025-01-01'))
    assert_equal(0, result['commits'])
    assert_equal(0, result['hoc'])
  end

  def test_real_total_commits_pushed_raises_when_repo_not_found
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => nil }
    end
    assert_raises(Fbe::Error) { graph.total_commits_pushed('foo', 'bar', Time.parse('2025-01-01')) }
  end

  def test_real_total_commits_pushed_bounds_history_by_till
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    qry = ''
    graph.define_singleton_method(:query) do |q|
      qry = q
      { 'repository' => { 'defaultBranchRef' => nil } }
    end
    graph.total_commits_pushed('foo', 'bar', Time.parse('2024-01-05T07:00:00Z'), Time.parse('2024-02-09T21:13:44Z'))
    assert_includes(qry, 'until: "2024-02-09T21:13:44Z"', 'the history has no upper bound on the commit date')
  end

  def test_real_total_commits_pushed_keeps_till_on_every_page
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    pages = []
    graph.define_singleton_method(:query) do |q|
      pages << q
      {
        'repository' => {
          'defaultBranchRef' => {
            'target' => {
              'history' => {
                'totalCount' => 2,
                'nodes' => [{ 'oid' => 'a1', 'parents' => { 'totalCount' => 1 }, 'additions' => 7, 'deletions' => 3 }],
                'pageInfo' => { 'endCursor' => 'Y3Vyc29y', 'hasNextPage' => pages.size < 2 }
              }
            }
          }
        }
      }
    end
    graph.total_commits_pushed('foo', 'bar', Time.parse('2024-01-05T07:00:00Z'), Time.parse('2024-02-09T21:13:44Z'))
    assert_equal(
      2, pages.count { _1.include?('until: "2024-02-09T21:13:44Z"') },
      'a page of the history goes out without the upper bound on the commit date'
    )
  end

  def test_fake_total_commits_pushed_takes_till
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.total_commits_pushed(
      'foo', 'foo', Time.parse('2025-12-11T15:00:00Z'), Time.parse('2025-12-25T15:00:00Z')
    )
    assert_equal(29, h['commits'], 'the fake does not take the upper bound on the commit date')
  end

  def test_real_total_issues_created
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      { 'issues' => { 'issueCount' => 10 }, 'pulls' => { 'issueCount' => 3 } }
    end
    result = graph.total_issues_created('foo', 'bar', Time.parse('2025-01-01'), Time.parse('2025-02-01'))
    assert_equal(10, result['issues'])
    assert_equal(3, result['pulls'])
  end

  def test_real_total_issues_created_defaults_to_zero
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {}
    end
    result = graph.total_issues_created('foo', 'bar', Time.parse('2025-01-01'), Time.parse('2025-02-01'))
    assert_equal(0, result['issues'])
    assert_equal(0, result['pulls'])
  end

  def test_real_total_issues_created_bounds_the_issue_search
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    since = Time.parse('2020-01-01T00:00:00Z') + random.rand(1..100_000_000)
    till = since + random.rand(1..1_000_000)
    graph = Fbe::Graph.new(token: 'test')
    asked = ''
    graph.define_singleton_method(:query) do |qry|
      asked = qry
      { 'issues' => { 'issueCount' => 1 }, 'pulls' => { 'issueCount' => 1 } }
    end
    graph.total_issues_created('foo', 'bar', since, till)
    assert_includes(
      asked, "type:issue created:#{since.utc.iso8601}..#{till.utc.iso8601}",
      "the issue search is not bounded by the window given, seed #{seed}"
    )
  end

  def test_real_total_issues_created_bounds_the_pull_search
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    since = Time.parse('2020-01-01T00:00:00Z') + random.rand(1..100_000_000)
    till = since + random.rand(1..1_000_000)
    graph = Fbe::Graph.new(token: 'test')
    asked = ''
    graph.define_singleton_method(:query) do |qry|
      asked = qry
      { 'issues' => { 'issueCount' => 1 }, 'pulls' => { 'issueCount' => 1 } }
    end
    graph.total_issues_created('foo', 'bar', since, till)
    assert_includes(
      asked, "type:pr created:#{since.utc.iso8601}..#{till.utc.iso8601}",
      "the pull search is not bounded by the window given, seed #{seed}"
    )
  end

  def test_real_total_releases_published
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    calls = 0
    graph.define_singleton_method(:query) do |_qry|
      calls += 1
      {
        'repository' => {
          'releases' => {
            'nodes' => [
              { 'isDraft' => false, 'publishedAt' => '2025-06-01T00:00:00Z' },
              { 'isDraft' => true, 'publishedAt' => '2025-06-01T00:00:00Z' },
              { 'isDraft' => false, 'publishedAt' => '2024-01-01T00:00:00Z' }
            ],
            'pageInfo' => { 'endCursor' => nil, 'hasNextPage' => false }
          }
        }
      }
    end
    result = graph.total_releases_published('foo', 'bar', Time.parse('2025-01-01'))
    assert_equal(1, result['releases'])
    assert_equal(1, calls)
  end

  def test_real_pull_requests_with_reviews
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pullRequests' => {
            'nodes' => [
              {
                'id' => 'PR_1',
                'number' => 1,
                'updatedAt' => '2025-08-02T12:00:00Z',
                'timelineItems' => { 'nodes' => [{ 'id' => 'rev_1' }] }
              },
              {
                'id' => 'PR_2',
                'number' => 2,
                'updatedAt' => '2025-08-02T13:00:00Z',
                'timelineItems' => { 'nodes' => [] }
              }
            ],
            'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil }
          }
        }
      }
    end
    result = graph.pull_requests_with_reviews('foo', 'bar', Time.parse('2025-08-01T18:00:00Z'))
    assert_equal(1, result['pulls_with_reviews'].size)
    assert_equal(1, result['pulls_with_reviews'][0]['number'])
    refute(result['has_next_page'])
    assert_nil(result['next_cursor'])
  end

  def test_pull_requests_with_reviews_stops_once_page_is_older_than_since
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pullRequests' => {
            'nodes' => [
              {
                'id' => 'PR_1',
                'number' => 1,
                'updatedAt' => '2025-01-01T00:00:00Z',
                'timelineItems' => { 'nodes' => [] }
              }
            ],
            'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 'c1' }
          }
        }
      }
    end
    result = graph.pull_requests_with_reviews('foo', 'bar', Time.parse('2025-08-01T18:00:00Z'))
    refute(result['has_next_page'])
  end

  def test_real_pull_request_reviews
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pr_2' => {
            'id' => 'PR_2',
            'number' => 2,
            'reviews' => {
              'nodes' => [
                { 'id' => 'rev_1', 'submittedAt' => '2025-10-02T12:58:42Z' }
              ],
              'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil }
            }
          }
        }
      }
    end
    pulls = graph.pull_request_reviews('foo', 'bar', pulls: [[2, nil]])
    assert_equal(1, pulls.size)
    assert_equal(2, pulls[0]['number'])
    assert_equal(1, pulls[0]['reviews'].size)
  end

  def test_real_pull_request_reviews_gives_submitted_at_as_time
    seed = Random.new_seed
    time = Time.at(Random.new(seed).rand(1_500_000_000..1_800_000_000)).utc
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pr_7' => {
            'id' => 'PR_7', 'number' => 7,
            'reviews' => {
              'nodes' => [{ 'id' => 'rev_ж', 'submittedAt' => time.iso8601 }],
              'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil }
            }
          }
        }
      }
    end
    assert_equal(
      time, graph.pull_request_reviews('ёж', 'ü', pulls: [[7, nil]]).first['reviews'].first['submitted_at'],
      "review submitted at #{time.iso8601} is not given as that Time (seed: #{seed})"
    )
  end

  def test_real_pull_request_reviews_gives_every_submitted_at_as_time
    seed = Random.new_seed
    random = Random.new(seed)
    times = Array.new(4) { Time.at(random.rand(1_500_000_000..1_800_000_000)).utc }
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => times.each_slice(2).with_index.to_h do |pair, i|
          [
            "pr_#{i}",
            {
              'id' => "PR_#{i}", 'number' => i,
              'reviews' => {
                'nodes' => pair.map { |t| { 'id' => "rev_#{t.iso8601}", 'submittedAt' => t.iso8601 } },
                'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil }
              }
            }
          ]
        end
      }
    end
    assert_equal(
      times,
      graph.pull_request_reviews('a', 'b', pulls: [[0, nil], [1, nil]]).flat_map do |p|
        p['reviews'].map { |r| r['submitted_at'] }
      end,
      "reviews of two pulls are not given with their submission Times (seed: #{seed})"
    )
  end

  def test_real_issue_type_event_gives_created_at_as_time
    seed = Random.new_seed
    time = Time.at(Random.new(seed).rand(1_500_000_000..1_800_000_000)).utc
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'node' => {
          '__typename' => 'IssueTypeAddedEvent', 'createdAt' => time.iso8601,
          'issueType' => { 'id' => 'it1', 'name' => 'Ошибка', 'description' => '' },
          'actor' => { '__typename' => 'User', 'login' => 'ж', 'databaseId' => 1, 'name' => 'Ж' }
        }
      }
    end
    assert_equal(
      time, graph.issue_type_event('ITAE_x')['created_at'],
      "issue type event created at #{time.iso8601} is not given as that Time (seed: #{seed})"
    )
  end

  def test_real_changed_issue_type_event_gives_created_at_as_time
    seed = Random.new_seed
    time = Time.at(Random.new(seed).rand(1_500_000_000..1_800_000_000)).utc
    graph = Fbe::Graph.new(token: 'test')
    graph.define_singleton_method(:query) do |_qry|
      {
        'node' => {
          '__typename' => 'IssueTypeChangedEvent', 'createdAt' => time.iso8601,
          'issueType' => { 'id' => 'it2', 'name' => 'Задача', 'description' => '' },
          'prevIssueType' => { 'id' => 'it1', 'name' => 'Ошибка', 'description' => '' },
          'actor' => { '__typename' => 'Bot', 'login' => 'бот', 'databaseId' => 2 }
        }
      }
    end
    assert_equal(
      time, graph.issue_type_event('ITCE_x')['created_at'],
      "changed issue type event created at #{time.iso8601} is not given as that Time (seed: #{seed})"
    )
  end

  def test_real_pull_request_reviews_omits_after_when_cursor_is_nil
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    captured = nil
    page = { 'nodes' => [], 'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil } }
    graph.define_singleton_method(:query) do |qry|
      captured = qry
      { 'repository' => { 'pullRequests' => page } }
    end
    graph.pull_requests_with_reviews('foo', 'bar', Time.parse('2025-08-01T18:00:00Z'), cursor: nil)
    refute_includes(captured, 'after: ""')
  end

  def test_pull_request_reviews_skips_pull_that_no_longer_exists
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pr_2' => nil,
          'pr_5' => {
            'id' => 'PR_5',
            'number' => 5,
            'reviews' => { 'nodes' => [], 'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil } }
          }
        }
      }
    end
    pulls = graph.pull_request_reviews('foo', 'bar', pulls: [[2, nil], [5, nil]])
    assert_equal(1, pulls.size)
  end

  def test_pull_request_reviews_skips_pending_review
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'pr_2' => {
            'id' => 'PR_2',
            'number' => 2,
            'reviews' => {
              'nodes' => [
                { 'id' => 'rev_1', 'submittedAt' => '2025-10-02T12:58:42Z' },
                { 'id' => 'rev_2', 'submittedAt' => nil }
              ],
              'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil }
            }
          }
        }
      }
    end
    pulls = graph.pull_request_reviews('foo', 'bar', pulls: [[2, nil]])
    assert_equal(['rev_1'], pulls[0]['reviews'].map { _1['id'] })
  end

  def test_pull_request_reviews_returns_empty_when_all_pulls_no_longer_exist
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => { 'pr_2' => nil, 'pr_5' => nil } }
    end
    pulls = graph.pull_request_reviews('foo', 'bar', pulls: [[2, nil], [5, nil]])
    assert_empty(pulls)
  end

  def test_pull_request_reviews_omits_after_when_cursor_is_nil
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    captured = nil
    reviews = { 'nodes' => [], 'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil } }
    graph.define_singleton_method(:query) do |qry|
      captured = qry
      { 'repository' => { 'pr_2' => { 'id' => 'PR_x', 'number' => 2, 'reviews' => reviews } } }
    end
    graph.pull_request_reviews('foo', 'bar', pulls: [[2, nil]])
    refute_includes(captured, 'after: ""')
  end

  def test_pull_request_reviews_returns_empty_when_no_pulls_given
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |qry|
      raise(Fbe::Error, "GitHub GraphQL query failed: empty selection in #{qry}")
    end
    pulls = graph.pull_request_reviews("владелец-#{random.rand(1000)}", "リポ-#{random.rand(1000)}", pulls: [])
    assert_empty(pulls, "reviews are not empty for no pulls with seed #{seed}")
  end

  def test_pull_request_reviews_dont_query_github_when_no_pulls_given
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    graph = Fbe::Graph.new(token: 'fake')
    sent = false
    graph.define_singleton_method(:query) do |_qry|
      sent = true
      { 'repository' => {} }
    end
    graph.pull_request_reviews("ü-#{random.rand(1000)}", "ñ-#{random.rand(1000)}", pulls: [])
    refute(sent, "query is sent to GitHub for no pulls with seed #{seed}")
  end

  def test_total_releases_published_omits_after_when_cursor_is_nil
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    captured = nil
    page = { 'nodes' => [], 'pageInfo' => { 'hasNextPage' => false, 'endCursor' => nil } }
    graph.define_singleton_method(:query) do |qry|
      captured = qry
      { 'repository' => { 'releases' => page } }
    end
    graph.total_releases_published('foo', 'bar', Time.parse('2025-08-01T18:00:00Z'))
    refute_includes(captured, 'after: ""')
  end

  def test_total_releases_published_includes_since_and_till
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    since = Time.parse('2025-06-01T00:00:00Z')
    till = since + 60
    nodes =
      [since - 1, since, since + 30, till, till + 1].map do |date|
        { 'isDraft' => false, 'publishedAt' => date.iso8601 }
      end
    nodes << { 'isDraft' => true, 'publishedAt' => since.iso8601 }
    graph.define_singleton_method(:query) do |_qry|
      { 'repository' => { 'releases' => { 'nodes' => nodes, 'pageInfo' => { 'hasNextPage' => false } } } }
    end
    result = graph.total_releases_published('foo', 'bar', since, till:)
    assert_equal(3, result['releases'])
  end

  def test_total_releases_published_continues_at_since
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    since = Time.parse('2025-06-01T00:00:00Z')
    calls = 0
    graph.define_singleton_method(:query) do |_qry|
      calls += 1
      raise(Fbe::Error, 'too many release pages requested') if calls > 2
      nodes = [{ 'isDraft' => false, 'publishedAt' => since.iso8601 }]
      page = { 'nodes' => nodes, 'pageInfo' => { 'hasNextPage' => calls == 1, 'endCursor' => 'next' } }
      { 'repository' => { 'releases' => page } }
    end
    result = graph.total_releases_published('foo', 'bar', since, till: since + 60)
    assert_equal(2, result['releases'])
    assert_equal(2, calls)
  end

  def test_total_releases_published_stops_at_old_releases_with_drafts
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    calls = 0
    graph.define_singleton_method(:query) do |_qry|
      calls += 1
      raise(Fbe::Error, 'unnecessary release page requested') if calls > 1
      nodes = [
        { 'isDraft' => true, 'publishedAt' => nil },
        { 'isDraft' => false, 'publishedAt' => '2024-01-01T00:00:00Z' }
      ]
      page = { 'nodes' => nodes, 'pageInfo' => { 'hasNextPage' => true, 'endCursor' => 'next' } }
      { 'repository' => { 'releases' => page } }
    end
    result = graph.total_releases_published('foo', 'bar', Time.parse('2025-01-01T00:00:00Z'))
    assert_equal(0, result['releases'])
    assert_equal(1, calls)
  end

  def test_total_releases_published_dont_count_after_till
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    owner = "Ω#{random.rand(1_000_000)}"
    name = "λ#{random.rand(1_000_000)}"
    graph = Fbe::Graph.new(token: 'fake')
    graph.define_singleton_method(:query) do |_qry|
      {
        'repository' => {
          'releases' => {
            'nodes' => [
              { 'isDraft' => false, 'publishedAt' => '2025-07-01T00:00:00Z' },
              { 'isDraft' => false, 'publishedAt' => '2025-03-01T00:00:00Z' },
              { 'isDraft' => false, 'publishedAt' => '2024-11-01T00:00:00Z' }
            ],
            'pageInfo' => { 'endCursor' => nil, 'hasNextPage' => false }
          }
        }
      }
    end
    result = graph.total_releases_published(
      owner, name, Time.parse('2025-01-01T00:00:00Z'), till: Time.parse('2025-05-01T00:00:00Z')
    )
    assert_equal(1, result['releases'], "a release published after the till moment is counted, seed: #{seed}")
  end

  def test_total_releases_published_reads_past_the_first_page
    WebMock.disable_net_connect!
    graph = Fbe::Graph.new(token: 'fake')
    pages = [
      [{ 'isDraft' => false, 'publishedAt' => '2025-04-01T00:00:00Z' }, { 'hasNextPage' => true, 'endCursor' => 'C1' }],
      [{ 'isDraft' => false, 'publishedAt' => '2025-03-01T00:00:00Z' }, { 'hasNextPage' => false, 'endCursor' => nil }]
    ]
    queries = []
    graph.define_singleton_method(:query) do |qry|
      queries << qry
      node, info = pages.shift
      { 'repository' => { 'releases' => { 'nodes' => [node], 'pageInfo' => info } } }
    end
    result = graph.total_releases_published(
      'foo', 'bar', Time.parse('2025-01-01T00:00:00Z'), till: Time.parse('2025-05-01T00:00:00Z')
    )
    assert_equal(2, result['releases'], 'the releases of the second page are not counted')
    assert_includes(queries.last, 'after: "C1"')
  end

  def test_total_releases_published_stops_paging_at_since_when_till_is_later
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    owner = "Ω#{random.rand(1_000_000)}"
    name = "λ#{random.rand(1_000_000)}"
    graph = Fbe::Graph.new(token: 'fake')
    calls = 0
    graph.define_singleton_method(:query) do |_qry|
      calls += 1
      raise(Fbe::Error, "too many pages of releases requested: #{calls}") if calls > 4
      {
        'repository' => {
          'releases' => {
            'nodes' => [{ 'isDraft' => false, 'publishedAt' => '2023-02-01T00:00:00Z' }],
            'pageInfo' => { 'endCursor' => 'MjU', 'hasNextPage' => true }
          }
        }
      }
    end
    graph.total_releases_published(
      owner, name, Time.parse('2024-01-01T00:00:00Z'), till: Time.parse('2030-01-01T00:00:00Z')
    )
    assert_equal(1, calls, "paging does not stop on a page older than since, seed: #{seed}")
  end

  def test_fake_total_releases_published_dont_count_after_till
    WebMock.disable_net_connect!
    seed = Random.new_seed
    random = Random.new(seed)
    owner = "Ω#{random.rand(1_000_000)}"
    name = "λ#{random.rand(1_000_000)}"
    since = Time.parse('2025-12-16T15:00:00Z') + random.rand(1..1_000)
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    h = graph.total_releases_published(owner, name, since, till: since + 60)
    assert_equal(1, h['releases'], "the fake counts releases published after the till moment, seed: #{seed}")
  end

  def test_fake_conversation_has_the_shape_the_query_asks_for
    WebMock.disable_net_connect!
    graph = Fbe.github_graph(options: Judges::Options.new('testing' => true), loog: Loog::NULL, global: {})
    thread = graph.resolved_conversations('zerocracy', 'baza', 42).first
    assert_equal(%w[endCursor hasNextPage], thread['comments']['pageInfo'].keys.sort)
    thread['comments']['nodes'].each do |c|
      assert_equal(%w[login], c['author'].keys)
    end
  end
end
