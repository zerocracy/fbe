# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'graphql/client'
require 'graphql/client/http'
require 'json'
require 'loog'
require_relative '../fbe'

# Creates an instance of {Fbe::Graph}.
#
# @param [Judges::Options] options The options available globally
# @param [Hash] global Hash of global options
# @param [Loog] loog Logging facility
# @return [Fbe::Graph] The instance of the class
def Fbe.github_graph(options: $options, global: $global, loog: $loog)
  global[:mutex] ||= Mutex.new
  global[:mutex].synchronize do
    global[:github_graph] ||=
      if Fbe.testing?(options)
        loog.debug('The connection to GitHub GraphQL API is mocked')
        Fbe::Graph::Fake.new
      else
        Fbe::Graph.new(token: options.github_token || ENV.fetch('GITHUB_TOKEN', nil))
      end
  end
end

# Interprets the +testing+ option as a Boolean.
#
# @param [Judges::Options] options The options available globally
# @return [Boolean] TRUE only when +testing+ is truthy and not the String "false"
def Fbe.testing?(options)
  case options.testing
  when nil, false then false
  when true then true
  else
    case options.testing.to_s.strip.downcase
    when 'true' then true
    when 'false' then false
    else
      raise(Fbe::Error, "Unrecognized value of the 'testing' option: #{options.testing.inspect}")
    end
  end
end

# A client to GitHub GraphQL.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class Fbe::Graph # rubocop:disable Metrics/ClassLength
  MAX_PAGES = 100
  private_constant :MAX_PAGES

  def initialize(token:, host: 'api.github.com')
    @token = token
    @host = host
  end

  # Executes a GraphQL query against the GitHub API.
  #
  # @param [String] qry The GraphQL query to execute
  # @return [GraphQL::Client::Response] The query result data
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   result = graph.query('{viewer {login}}')
  #   puts result.viewer.login #=> "octocat"
  def query(qry)
    result = client.query(client.parse(qry))
    messages = result.errors.messages.values.flatten
    messages += result.data.errors.messages.values.flatten if result.data
    raise(Fbe::Error, "GitHub GraphQL query failed: #{messages.join('; ')}") unless messages.empty?
    result.data
  end

  # Retrieves resolved conversation threads from a pull request.
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Integer] number The pull request number
  # @return [Array<Hash>] An array of resolved conversation threads with their comments
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   threads = graph.resolved_conversations('octocat', 'Hello-World', 42)
  #   threads.first['comments']['nodes'].first['body'] #=> "Great work!"
  def resolved_conversations(owner, name, number)
    threads = []
    cursor = nil
    loop do
      after = "after: #{literal(cursor)}, " unless cursor.nil?
      page =
        query(
          <<~GRAPHQL
            {
              repository(owner: #{literal(owner)}, name: #{literal(name)}) {
                pullRequest(number: #{numeric(number)}) {
                  reviewThreads(#{after}first: 100) {
                    nodes {
                      id
                      isResolved
                      comments(first: 100) {
                        nodes {
                          id
                          body
                          author {
                            login
                          }
                          createdAt
                        }
                        pageInfo {
                          endCursor
                          hasNextPage
                        }
                      }
                    }
                    pageInfo {
                      endCursor
                      hasNextPage
                    }
                  }
                }
              }
            }
          GRAPHQL
        )&.to_h&.dig('repository', 'pullRequest', 'reviewThreads')
      break if page.nil?
      threads.concat(page['nodes'] || [])
      break unless page.dig('pageInfo', 'hasNextPage')
      cursor = page.dig('pageInfo', 'endCursor')
    end
    threads.filter_map { |thread| with_comments(thread) if thread['isResolved'] }
  end

  # Gets the total number of commits in a branch.
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [String] branch The branch name (e.g., "master" or "main")
  # @param [Array<Array<String, String, String>>] repos List of owner, name, branch
  # @return [Integer, Array<Hash>] The total number of commits in the branch or array with hash
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   count = graph.total_commits('octocat', 'Hello-World', 'main')
  #   puts count #=> 42
  # @example
  #   result = Fbe.github_graph.total_commits(
  #     repos: [
  #       ['zerocracy', 'fbe', 'master'],
  #       ['zerocracy', 'judges-action', 'master']
  #     ]
  #   )
  #   puts result #=>
  #   [{"owner"=>"zerocracy", "name"=>"fbe", "branch"=>"master", "total_commits"=>754},
  #    {"owner"=>"zerocracy", "name"=>"judges-action", "branch"=>"master", "total_commits"=>2251}]
  def total_commits(owner = nil, name = nil, branch = nil, repos: nil) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    raise(Fbe::Error, 'Need owner, name and branch or repos') if owner.nil? && name.nil? && branch.nil? && repos.nil?
    raise(Fbe::Error, 'Owner, name and branch is required') if (owner.nil? || name.nil? || branch.nil?) && repos.nil?
    raise(Fbe::Error, 'Repos list cannot be empty') if owner.nil? && name.nil? && branch.nil? && repos&.empty?
    if (!owner.nil? || !name.nil? || !branch.nil?) && !repos.nil?
      raise(Fbe::Error, 'Need only owner, name and branch or repos')
    end
    repos ||= [[owner, name, branch]]
    requests =
      repos.each_with_index.map do |(owner, name, branch), i|
        <<~GRAPHQL
          repo_#{i}: repository(owner: #{literal(owner)}, name: #{literal(name)}) {
            ref(qualifiedName: #{literal(branch)}) {
              target {
                ... on Commit {
                  history {
                    totalCount
                  }
                }
              }
            }
          }
        GRAPHQL
      end
    if owner && name && branch
      result = query("{\n#{requests.join("\n")}\n}")
      ref = result.repo_0&.ref
      raise(Fbe::Error, "Repository '#{owner}/#{name}' or branch '#{branch}' not found") unless ref&.target&.history
      ref.target.history.total_count
    else
      data = query_with_partial_data("{\n#{requests.join("\n")}\n}")
      failed = data.errors.messages
      repos.each_with_index.filter_map do |(owner, name, branch), i|
        next if failed["repo_#{i}"]&.any?
        ref = data.public_send(:"repo_#{i}")&.ref
        next unless ref&.target&.history
        {
          'owner' => owner,
          'name' => name,
          'branch' => branch,
          'total_commits' => ref.target.history.total_count
        }
      end
    end
  end

  # Gets the total number of issues and pull requests in a repository.
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @return [Hash] A hash with 'issues' and 'pulls' counts
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   counts = graph.total_issues_and_pulls('octocat', 'Hello-World')
  #   puts counts #=> {"issues"=>42, "pulls"=>17}
  def total_issues_and_pulls(owner, name)
    result = query(
      <<~GRAPHQL
        {
          repository(owner: #{literal(owner)}, name: #{literal(name)}) {
            issues {
              totalCount
            }
            pullRequests {
              totalCount
            }
          }
        }
      GRAPHQL
    ).to_h
    raise(Fbe::Error, "Repository '#{owner}/#{name}' not found") if result['repository'].nil?
    {
      'issues' => result.dig('repository', 'issues', 'totalCount') || 0,
      'pulls' => result.dig('repository', 'pullRequests', 'totalCount') || 0
    }
  end

  # Get info about issue type event
  #
  # @param [String] node_id ID of the event object
  # @return [Hash] A hash with issue type event
  def issue_type_event(node_id)
    result = query(
      <<~GRAPHQL
        {
          node(id: #{literal(node_id)}) {
            __typename
            ... on IssueTypeAddedEvent {
              id
              createdAt
              issueType { ...IssueTypeFragment }
              actor { ...ActorFragment }
            }
            ... on IssueTypeChangedEvent {
              id
              createdAt
              issueType { ...IssueTypeFragment }
              prevIssueType { ...IssueTypeFragment }
              actor { ...ActorFragment }
            }
            ... on IssueTypeRemovedEvent {
              id
              createdAt
              issueType { ...IssueTypeFragment }
              actor { ...ActorFragment }
            }
          }
        }
        fragment ActorFragment on Actor {
          __typename
          login
          ... on User { databaseId name email }
          ... on Bot { databaseId }
          ... on EnterpriseUserAccount { user { databaseId name email } }
          ... on Mannequin { claimant { databaseId name email } }
        }
        fragment IssueTypeFragment on IssueType {
          id
          name
          description
        }
      GRAPHQL
    ).to_h
    type = result.dig('node', '__typename')
    return unless %w[IssueTypeAddedEvent IssueTypeChangedEvent IssueTypeRemovedEvent].include?(type)
    previous =
      if type == 'IssueTypeChangedEvent'
        {
          'id' => result.dig('node', 'prevIssueType', 'id'),
          'name' => result.dig('node', 'prevIssueType', 'name'),
          'description' => result.dig('node', 'prevIssueType', 'description')
        }
      end
    {
      'type' => type,
      'created_at' => Time.parse(result.dig('node', 'createdAt')),
      'issue_type' => {
        'id' => result.dig('node', 'issueType', 'id'),
        'name' => result.dig('node', 'issueType', 'name'),
        'description' => result.dig('node', 'issueType', 'description')
      },
      'prev_issue_type' => previous,
      'actor' => {
        'login' => result.dig('node', 'actor', 'login'),
        'type' => result.dig('node', 'actor', '__typename'),
        'id' => result.dig('node', 'actor', 'databaseId') ||
          result.dig('node', 'actor', 'user', 'databaseId') ||
          result.dig('node', 'actor', 'claimant', 'databaseId'),
        'name' => result.dig('node', 'actor', 'name') ||
          result.dig('node', 'actor', 'user', 'name') ||
          result.dig('node', 'actor', 'claimant', 'name'),
        'email' => result.dig('node', 'actor', 'email') ||
          result.dig('node', 'actor', 'user', 'email') ||
          result.dig('node', 'actor', 'claimant', 'email')
      }
    }
  end

  # Get pulls id and number with review from since
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Time] since The datetime from
  # @param [String, nil] cursor Github cursor for next page
  # @return [Hash] A hash with pulls
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   cursor = nil
  #   pulls = []
  #   loop do
  #     json = graph.pull_requests_with_reviews(
  #       'zerocracy', 'judges-action', Time.parse('2025-08-01T18:00:00Z'), cursor:
  #     )
  #     json['pulls_with_reviews'].each do |p|
  #       pulls.push(p['number'])
  #     end
  #     break unless json['has_next_page']
  #     cursor = json['next_cursor']
  #   end
  def pull_requests_with_reviews(owner, name, since, cursor: nil)
    after = "after: #{literal(cursor)}, " unless cursor.nil?
    result = query(
      <<~GRAPHQL
        {
          repository(owner: #{literal(owner)}, name: #{literal(name)}) {
            pullRequests(#{after}first: 100, orderBy: { field: UPDATED_AT, direction: DESC }) {
              nodes {
                id
                number
                updatedAt
                timelineItems(first: 1, itemTypes: [PULL_REQUEST_REVIEW], since: "#{since.utc.iso8601}") {
                  nodes {
                    ... on PullRequestReview { id }
                  }
                }
              }
              pageInfo {
                hasNextPage
                endCursor
              }
            }
          }
        }
      GRAPHQL
    ).to_h
    nodes = result.dig('repository', 'pullRequests', 'nodes')
    raise(Fbe::Error, "Repository '#{owner}/#{name}' not found") if nodes.nil?
    exhausted = !nodes.empty? && nodes.all? { Time.parse(_1['updatedAt']) < since }
    {
      'pulls_with_reviews' => nodes.filter_map do |pull|
        next if pull.dig('timelineItems', 'nodes').empty?
        {
          'id' => pull['id'],
          'number' => pull['number']
        }
      end,
      'has_next_page' => !exhausted && result.dig('repository', 'pullRequests', 'pageInfo', 'hasNextPage'),
      'next_cursor' => result.dig('repository', 'pullRequests', 'pageInfo', 'endCursor')
    }
  end

  # Get reviews by pull numbers
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Array<Array<Integer, (String, nil)>>] pulls Array of pull number and Github cursor
  # @return [Hash] A hash with reviews
  # @example
  #   graph = Fbe::Graph.new(token: 'github_token')
  #   queue = [[1108, nil], [1105, nil]]
  #   until queue.empty?
  #     pulls = graph.pull_request_reviews('zerocracy', 'judges-action', pulls: queue.shift(10))
  #     pulls.each do |pull|
  #       puts pull['id'], pull['number']
  #       pull['reviews'].each do |r|
  #         puts r['id'], r['submitted_at']
  #       end
  #     end
  #     pulls.select { _1['reviews_has_next_page'] }.each do |p|
  #       queue.push([p['number'], p['reviews_next_cursor']])
  #     end
  #   end
  # @note Each review includes its author (login and __typename) and state; author may be nil.
  def pull_request_reviews(owner, name, pulls: [])
    return [] if pulls.empty?
    requests =
      pulls.map do |number, cursor|
        num = numeric(number)
        after = "after: #{literal(cursor)}, " unless cursor.nil?
        <<~GRAPHQL
          pr_#{num}: pullRequest(number: #{num}) {
            id
            number
            reviews(#{after}first: 100) {
              nodes {
                id
                submittedAt
                author {
                  login
                  __typename
                }
                state
              }
              pageInfo {
                hasNextPage
                endCursor
              }
            }
          }
        GRAPHQL
      end
    result = query(
      <<~GRAPHQL
        {
          repository(owner: #{literal(owner)}, name: #{literal(name)}) {
            #{requests.join("\n")}
          }
        }
      GRAPHQL
    ).to_h
    repository = result['repository']
    raise(Fbe::Error, "Repository '#{owner}/#{name}' not found") if repository.nil?
    repository.filter_map do |_k, v|
      next if v.nil?
      {
        'id' => v['id'],
        'number' => v['number'],
        'reviews' => v.dig('reviews', 'nodes').filter_map do |r|
          next if r['submittedAt'].nil?
          {
            'id' => r['id'],
            'submitted_at' => Time.parse(r['submittedAt']),
            'author' => r['author'],
            'state' => r['state']
          }
        end,
        'reviews_has_next_page' => v.dig('reviews', 'pageInfo', 'hasNextPage'),
        'reviews_next_cursor' => v.dig('reviews', 'pageInfo', 'endCursor')
      }
    end
  end

  # Get total commits pushed to default branch
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Time] since The datetime from
  # @param [Time] till The datetime to, the moment of the call by default
  # @return [Hash] A hash with total commits and hocs
  def total_commits_pushed(owner, name, since, till = Time.now)
    cursor = nil
    total = 0
    hoc = 0
    pages = 0
    loop do
      pages += 1
      if pages > MAX_PAGES
        raise(Fbe::Error, "Too many pages (>#{MAX_PAGES}) while counting commits in '#{owner}/#{name}'")
      end
      after = "after: #{literal(cursor)}, " unless cursor.nil?
      result = query(
        <<~GRAPHQL
          {
            repository(owner: #{literal(owner)}, name: #{literal(name)}) {
              defaultBranchRef {
                target {
                  ... on Commit {
                    history(#{after}first: 100, since: "#{since.utc.iso8601}", until: "#{till.utc.iso8601}") {
                      totalCount
                      nodes {
                        oid
                        parents {
                          totalCount
                        }
                        additions
                        deletions
                      }
                      pageInfo {
                        endCursor
                        hasNextPage
                      }
                    }
                  }
                }
              }
            }
          }
        GRAPHQL
      ).to_h
      repository = result['repository']
      raise(Fbe::Error, "Repository '#{owner}/#{name}' not found") if repository.nil?
      commits = repository.dig('defaultBranchRef', 'target', 'history', 'nodes')
      hoc += commits.nil? ? 0 : commits.sum { (_1['additions'] || 0) + (_1['deletions'] || 0) }
      total = repository.dig('defaultBranchRef', 'target', 'history', 'totalCount') || 0
      break unless repository.dig('defaultBranchRef', 'target', 'history', 'pageInfo', 'hasNextPage')
      newcursor = repository.dig('defaultBranchRef', 'target', 'history', 'pageInfo', 'endCursor')
      break if newcursor.nil? || newcursor == cursor
      cursor = newcursor
    end
    {
      'commits' => total,
      'hoc' => hoc
    }
  end

  # Get total count issues and pulls created within the specified window
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Time] since The datetime from
  # @param [Time] till The datetime to
  # @return [Hash] A hash with total issues and pulls
  def total_issues_created(owner, name, since, till = Time.now)
    window = "created:#{since.utc.iso8601}..#{till.utc.iso8601}"
    result = query(
      <<~GRAPHQL
        {
          issues: search(
            query: "repo:#{owner}/#{name} type:issue #{window}",
            type: ISSUE
          ) {
            issueCount
          },
          pulls: search(
            query: "repo:#{owner}/#{name} type:pr #{window}",
            type: ISSUE
          ) {
            issueCount
          }
        }
      GRAPHQL
    ).to_h
    {
      'issues' => result.dig('issues', 'issueCount') || 0,
      'pulls' => result.dig('pulls', 'issueCount') || 0
    }
  end

  # Get total count releases from the specified date
  #
  # @param [String] owner The repository owner (username or organization)
  # @param [String] name The repository name
  # @param [Time] since The datetime from
  # @param [Time] till The datetime to, a release published later is not counted
  # @return [Hash] A hash with total releases
  def total_releases_published(owner, name, since, till: Time.now)
    total = 0
    cursor = nil
    pages = 0
    loop do
      pages += 1
      if pages > MAX_PAGES
        raise(Fbe::Error, "Too many pages (>#{MAX_PAGES}) while counting releases in '#{owner}/#{name}'")
      end
      after = "after: #{literal(cursor)}, " unless cursor.nil?
      result = query(
        <<~GRAPHQL
          {
            repository(owner: #{literal(owner)}, name: #{literal(name)}) {
              releases(#{after}first: 25, orderBy: { field: CREATED_AT, direction: DESC }) {
                nodes {
                  isDraft
                  publishedAt
                }
                pageInfo {
                  endCursor
                  hasNextPage
                }
              }
            }
          }
        GRAPHQL
      ).to_h
      releases = result.dig('repository', 'releases', 'nodes')
      break if releases.nil? || releases.empty?
      dates = releases.reject { _1['isDraft'] }.filter_map { _1['publishedAt'] && Time.parse(_1['publishedAt']) }
      total += dates.count { _1.between?(since, till) }
      break if releases.all? { _1['isDraft'] || (_1['publishedAt'] && Time.parse(_1['publishedAt']) < since) }
      break unless result.dig('repository', 'releases', 'pageInfo', 'hasNextPage')
      newcursor = result.dig('repository', 'releases', 'pageInfo', 'endCursor')
      break if newcursor.nil? || newcursor == cursor
      cursor = newcursor
    end
    { 'releases' => total }
  end

  private

  # Executes a batch GraphQL query, tolerating a per-alias error.
  #
  # Unlike {#query}, this does not raise when one aliased top-level field
  # (e.g. one repository in a batch) carries its own error, only when the
  # query as a whole failed. The caller is expected to check
  # +data.errors.messages[alias]+ before reading a given alias.
  #
  # @param [String] qry The GraphQL query to execute
  # @return [GraphQL::Client::Response] The (possibly partial) query result data
  def query_with_partial_data(qry)
    result = client.query(client.parse(qry))
    messages = result.errors.messages.values.flatten
    raise(Fbe::Error, "GitHub GraphQL query failed: #{messages.join('; ')}") unless messages.empty?
    result.data
  end

  # Renders a value as a GraphQL string literal, quotes and escaping included.
  #
  # A repository, a branch or a cursor is text that GitHub gave us or that a
  # user chose, and a quote is legal in a branch name, so pasting it between
  # two quotes of our own would end the literal early and break the query.
  #
  # @param [String] value The value to render
  # @return [String] The literal, its quotes included
  def literal(value)
    value.to_s.to_json
  end

  # Renders a pull request number, refusing anything that is not one.
  #
  # A number is pasted into the query text as it is, without quotes around it,
  # so a value that is not an Integer would become a part of the query and
  # could add fields to it or change the ones already there.
  #
  # @param [Integer] value The number to render
  # @return [Integer] The same number
  def numeric(value)
    unless value.is_a?(Integer)
      raise(Fbe::Error, "A pull request number must be an Integer, while #{value.class} was given")
    end
    value
  end

  # Reads the rest of the comments of one review thread.
  #
  # @param [Hash] thread The thread, with its first page of comments in it
  # @return [Hash] The same thread, with all its comments in it
  def with_comments(thread)
    comments = thread['comments']
    return thread if comments.nil?
    nodes = comments['nodes'].to_a
    info = comments['pageInfo'] || {}
    cursor = info['endCursor']
    while info['hasNextPage']
      page =
        query(
          <<~GRAPHQL
            {
              node(id: #{literal(thread['id'])}) {
                ... on PullRequestReviewThread {
                  comments(after: #{literal(cursor)}, first: 100) {
                    nodes {
                      id
                      body
                      author {
                        login
                      }
                      createdAt
                    }
                    pageInfo {
                      endCursor
                      hasNextPage
                    }
                  }
                }
              }
            }
          GRAPHQL
        )&.to_h&.dig('node', 'comments')
      break if page.nil?
      nodes += page['nodes'] || []
      info = page['pageInfo'] || {}
      cursor = info['endCursor']
    end
    thread.merge('comments' => comments.merge('nodes' => nodes, 'pageInfo' => info))
  end

  # Creates or returns a cached GraphQL client instance.
  #
  # @return [GraphQL::Client] A configured GraphQL client for GitHub
  def client
    @client ||=
      begin
        http = HTTP.new(@token, @host)
        schema = GraphQL::Client.load_schema(http)
        c = GraphQL::Client.new(schema:, execute: http)
        c.allow_dynamic_queries = true
        c
      end
  end

  # HTTP transport class for GraphQL client to communicate with GitHub API
  #
  # This class extends GraphQL::Client::HTTP to handle GitHub-specific
  # authentication and endpoints.
  class HTTP < GraphQL::Client::HTTP
    # Initializes a new HTTP transport with GitHub authentication.
    #
    # @param [String] token GitHub API token for authentication
    # @param [String] host GitHub API host (default: 'api.github.com')
    def initialize(token, host)
      @token = token
      super("https://#{host}/graphql")
    end

    # Provides headers for GraphQL requests including authentication.
    #
    # @param [Object] _context The GraphQL request context (unused)
    # @return [Hash] Headers for the request
    def headers(_context)
      { Authorization: "Bearer #{@token}" }
    end

    # Wraps each connection with bounded retries for read-only operations.
    #
    # @return [Connection] The transport used for one GraphQL request
    def connection
      Connection.new(super)
    end

    # Retries transient failures without repeating GraphQL mutations.
    class Connection
      def initialize(http)
        @http = http
      end

      # Makes at most five attempts for a query, but only one for a mutation.
      #
      # @param [Net::HTTPRequest] request The serialized GraphQL request
      # @return [Net::HTTPResponse] The final response, including a final error
      def request(request)
        attempts = 0
        readable = readable?(request)
        loop do
          begin
            response = @http.request(request)
            return response unless readable && response.is_a?(Net::HTTPServerError) && attempts < 4
          rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
            raise unless readable && attempts < 4
          end
          sleep((ENV['RACK_ENV'] == 'test' ? 0.01 : 4) * (2**attempts))
          attempts += 1
        end
      end

      private

      def readable?(request)
        payload = JSON.parse(request.body)
        operations = GraphQL.parse(payload.fetch('query')).definitions.grep(GraphQL::Language::Nodes::OperationDefinition)
        name = payload['operationName']
        operations = operations.select { _1.name == name } if name
        operations.one? && operations.first.operation_type == 'query'
      end
    end
  end

  # Fake GitHub GraphQL client for testing.
  #
  # This class mocks the GraphQL client interface and returns predictable
  # test data without making actual API calls. It's used when the application
  # is in testing mode.
  #
  # @example Using the fake client in tests
  #   fake = Fbe::Graph::Fake.new
  #   result = fake.total_commits('owner', 'repo', 'main')
  #   # => 1484 (always returns the same value)
  class Fake
    # Ad hoc GraphQL queries have no fixed shape, so this fake cannot fabricate
    # a response that matches what a real {Fbe::Graph#query} would return.
    #
    # @param [String] _query The GraphQL query (ignored)
    # @raise [Fbe::Error] Always, ad hoc queries are not supported in testing mode
    def query(_query)
      raise(Fbe::Error, 'Fbe::Graph::Fake does not support ad hoc GraphQL queries, use one of its dedicated methods')
    end

    # Returns mock resolved conversation threads.
    #
    # @param [String] owner Repository owner
    # @param [String] name Repository name
    # @param [Integer] number Pull request number
    # @return [Array<Hash>] Array of conversation threads
    # @example
    #   fake.resolved_conversations('zerocracy', 'baza', 172)
    #   # => [conversation data for zerocracy_baza]
    def resolved_conversations(owner, name, number)
      return [] unless owner.to_s.casecmp?('zerocracy') && name.to_s.casecmp?('baza') && number == 172
      [conversation('PRRT_kwDOK2_4A85BHZAR')]
    end

    # Returns mock issue and pull request counts.
    #
    # @param [String] _owner Repository owner (ignored)
    # @param [String] _name Repository name (ignored)
    # @return [Hash] Hash with 'issues' and 'pulls' counts
    # @example
    #   fake.total_issues_and_pulls('owner', 'repo')
    #   # => {"issues"=>23, "pulls"=>19}
    def total_issues_and_pulls(_owner, _name)
      {
        'issues' => 23,
        'pulls' => 19
      }
    end

    # Returns mock total commit count.
    #
    # @param [String] owner Repository owner
    # @param [String] name Repository name
    # @param [String] branch Branch name
    # @param [Array<Array<String, String, String>>] repos List of owner, name, branch
    # @return [Integer, Array<Hash>] Returns 1484 for single repo or array of hashes
    def total_commits(owner = nil, name = nil, branch = nil, repos: nil) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      raise(Fbe::Error, 'Need owner, name and branch or repos') if owner.nil? && name.nil? && branch.nil? && repos.nil?
      raise(Fbe::Error, 'Owner, name and branch is required') if (owner.nil? || name.nil? || branch.nil?) && repos.nil?
      raise(Fbe::Error, 'Repos list cannot be empty') if owner.nil? && name.nil? && branch.nil? && repos&.empty?
      if (!owner.nil? || !name.nil? || !branch.nil?) && !repos.nil?
        raise(Fbe::Error, 'Need only owner, name and branch or repos')
      end
      if owner && name && branch
        1484
      else
        repos.each_with_index.map do |(owner, name, branch), _i|
          {
            'owner' => owner,
            'name' => name,
            'branch' => branch,
            'total_commits' => 1484
          }
        end
      end
    end

    # Returns mock issue type event data.
    #
    # @param [String] node_id The event node ID
    # @return [Hash, nil] Event data for known IDs, nil otherwise
    # @example
    #   fake.issue_type_event('ITAE_examplevq862Ga8lzwAAAAQZanzv')
    #   # => {'type'=>'IssueTypeAddedEvent', ...}
    def issue_type_event(node_id)
      case node_id
      when 'ITAE_examplevq862Ga8lzwAAAAQZanzv'
        {
          'type' => 'IssueTypeAddedEvent',
          'created_at' => Time.parse('2025-05-11 18:17:16 UTC'),
          'issue_type' => {
            'id' => 'IT_exampleQls4BmRE0',
            'name' => 'Bug',
            'description' => 'An unexpected problem or behavior'
          },
          'prev_issue_type' => nil,
          'actor' => {
            'login' => 'yegor256',
            'type' => 'User',
            'id' => 526_301,
            'name' => 'Yegor',
            'email' => 'example@gmail.com'
          }
        }
      when 'ITCE_examplevq862Ga8lzwAAAAQZbq9S'
        {
          'type' => 'IssueTypeChangedEvent',
          'created_at' => Time.parse('2025-05-11 20:23:13 UTC'),
          'issue_type' => {
            'id' => 'IT_kwDODJdQls4BmREz',
            'name' => 'Task',
            'description' => 'A specific piece of work'
          },
          'prev_issue_type' => {
            'id' => 'IT_kwDODJdQls4BmRE0',
            'name' => 'Bug',
            'description' => 'An unexpected problem or behavior'
          },
          'actor' => {
            'login' => 'yegor256',
            'type' => 'User',
            'id' => 526_301,
            'name' => 'Yegor',
            'email' => 'example@gmail.com'
          }
        }
      when 'ITRE_examplevq862Ga8lzwAAAAQcqceV'
        {
          'type' => 'IssueTypeRemovedEvent',
          'created_at' => Time.parse('2025-05-11 22:09:42 UTC'),
          'issue_type' => {
            'id' => 'IT_kwDODJdQls4BmRE1',
            'name' => 'Feature',
            'description' => 'A request, idea, or new functionality'
          },
          'prev_issue_type' => nil,
          'actor' => {
            'login' => 'yegor256',
            'type' => 'User',
            'id' => 526_301,
            'name' => 'Yegor',
            'email' => 'example@gmail.com'
          }
        }
      end
    end

    def pull_requests_with_reviews(owner, name, since, **)
      pulls =
        pull_request_reviews(owner, name, pulls: [[2, nil], [5, nil], [21, nil]]).filter_map do |pull|
          pull.slice('id', 'number') if pull['reviews'].any? { |review| review['submitted_at'] >= since }
        end
      {
        'pulls_with_reviews' => pulls,
        'has_next_page' => false,
        'next_cursor' => 'Y3Vyc29yOnYyOpHOdh_xUw=='
      }
    end

    def pull_request_reviews(_owner, _name, **)
      [
        {
          'id' => 'PR_kwDOL6J6Ss6iprCx',
          'number' => 2,
          'reviews' => [
            {
              'id' => 'PRR_kwDOL6J6Ss647NCl', 'submitted_at' => Time.parse('2025-10-02 12:58:42 UTC'),
              'author' => { 'login' => 'reviewer', '__typename' => 'User' }, 'state' => 'APPROVED'
            },
            {
              'id' => 'PRR_kwDOL6J6Ss647NC8', 'submitted_at' => Time.parse('2025-10-02 15:58:42 UTC'),
              'author' => { 'login' => 'review-bot', '__typename' => 'Bot' }, 'state' => 'COMMENTED'
            }
          ],
          'reviews_has_next_page' => false,
          'reviews_next_cursor' => 'yc29yOnYyO1'
        },
        {
          'id' => 'PR_kwDOL6J6Ss6rhJ7T',
          'number' => 5,
          'reviews' => [
            {
              'id' => 'PRR_kwDOL6J6Ss64_mnn', 'submitted_at' => Time.parse('2025-10-03 15:58:42 UTC'),
              'author' => nil, 'state' => 'DISMISSED'
            }
          ],
          'reviews_has_next_page' => false,
          'reviews_next_cursor' => 'yc29yOnYyO2'
        },
        {
          'id' => 'PR_kwDOL6J6Ss6r13fG',
          'number' => 21,
          'reviews' => [
            {
              'id' => 'PRR_kwDOL6J6Ss65AbIA', 'submitted_at' => Time.parse('2025-10-04 15:58:42 UTC'),
              'author' => { 'login' => 'reviewer', '__typename' => 'User' }, 'state' => 'CHANGES_REQUESTED'
            }
          ],
          'reviews_has_next_page' => false,
          'reviews_next_cursor' => 'yc29yOnYyO3'
        }
      ]
    end

    def total_commits_pushed(_owner, _name, _since, _till = Time.now)
      {
        'commits' => 29,
        'hoc' => 1857
      }
    end

    def total_issues_created(_owner, _name, _since, _till = Time.now)
      {
        'issues' => 17,
        'pulls' => 8
      }
    end

    def total_releases_published(_owner, _name, since, till: Time.now)
      { 'releases' => (1..7).count { since + (_1 * 60) <= till } }
    end

    private

    # Generates mock conversation thread data.
    #
    # @param [String] id The conversation thread ID
    # @return [Hash] Mock conversation data with comments
    def conversation(id)
      {
        'id' => id,
        'isResolved' => true,
        'comments' => {
          'nodes' => [
            {
              'id' => 'PRRC_kwDOK2_4A85l3obO',
              'body' => 'first message',
              'author' => { 'login' => 'reviewer' },
              'createdAt' => '2024-08-08T09:41:46Z'
            },
            {
              'id' => 'PRRC_kwDOK2_4A85l3yTp',
              'body' => 'second message',
              'author' => { 'login' => 'programmer' },
              'createdAt' => '2024-08-08T10:01:55Z'
            }
          ],
          'pageInfo' => { 'endCursor' => 'Y3Vyc29yOnYyOpHOZd8k6Q==', 'hasNextPage' => false }
        }
      }
    end
  end
end
