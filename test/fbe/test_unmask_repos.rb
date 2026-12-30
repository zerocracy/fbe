# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/unmask_repos'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestUnmaskRepos < Fbe::Test
  def test_simple_use
    opts = Judges::Options.new(
      {
        'testing' => true,
        'repositories' => 'yegor256/tacit,zerocracy/*,-zerocracy/judges-action,zerocracy/datum'
      }
    )
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_predicate(list.size, :positive?)
    refute_includes(list, 'zerocracy/datum')
  end

  def test_filters_listed_repos_without_fetching_details
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    listing = [
      { full_name: 'foo/active', archived: false },
      { full_name: 'foo/archived', archived: true },
      { full_name: 'foo/excluded', archived: false }
    ].to_json
    [200, 404].each do |status|
      stub_request(:get, 'https://api.github.com/orgs/foo/repos?per_page=100&type=all').to_return(
        status:, body: listing, headers: { 'Content-Type' => 'application/json' }
      )
      stub_request(:get, 'https://api.github.com/users/foo/repos?per_page=100').to_return(
        body: listing, headers: { 'Content-Type' => 'application/json' }
      )
      options = Judges::Options.new({ 'repositories' => 'Foo/Active,Foo/Archived,foo/*,-foo/excluded' })
      assert_equal(['Foo/Active'], Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL))
      assert_not_requested(:get, %r{https://api.github.com/repos/})
    end
  end

  def test_filters_exact_repos_by_fetching_details
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    active = stub_request(:get, 'https://api.github.com/repos/foo/active').to_return(
      body: '{"archived":false}', headers: { 'Content-Type' => 'application/json' }
    )
    archived = stub_request(:get, 'https://api.github.com/repos/foo/archived').to_return(
      body: '{"archived":true}', headers: { 'Content-Type' => 'application/json' }
    )
    options = Judges::Options.new({ 'repositories' => 'foo/active,foo/archived' })
    assert_equal(['foo/active'], Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL))
    assert_requested(active, times: 1)
    assert_requested(archived, times: 1)
  end

  def test_excludes_a_repository_named_by_a_minus_mask
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/*,-yegor256/judges' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/factbase')
    refute_includes(list, 'yegor256/judges')
  end

  def test_iterates_them
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/tacit,zerocracy/*' })
    list = []
    Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL) do |n|
      list << n
    end
    assert_predicate(list.size, :positive?)
  end

  def test_stops_yielding_when_time_runs_out
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'foo/a,foo/b,foo/c', 'timeout' => 1 })
    list = []
    Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL, kickoff: Time.now) do |n|
      list << n
      sleep(1)
    end
    assert_equal(1, list.size, "all of #{list} were yielded, while the time was over after the first one")
  end

  def test_refuses_a_missing_mask
    assert_equal(
      'Repositories mask is not specified',
      assert_raises(Fbe::Error) do
        Fbe.unmask_repos(options: Judges::Options.new({ 'testing' => true }), global: {}, loog: Loog::NULL)
      end.message
    )
  end

  def test_fails_on_broken_names
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(status: 404)
    options = Judges::Options.new({ 'repositories' => 'foo/bar' })
    assert_raises(StandardError) { Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL).each.to_a }
  end

  def test_finds_case_insensitive
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'Yegor256/*' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_equal(2, list.size)
  end

  def test_deduplicates_repos_matched_by_overlapping_masks
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/factbase,Yegor256/*' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_equal(list.uniq.size, list.size, "duplicates found in #{list.inspect}")
    assert_includes(list, 'yegor256/factbase')
  end

  def test_deduplicates_masks_that_differ_in_case
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'Yegor256/Factbase,yegor256/f*' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_equal(1, list.size, "duplicates found in #{list.inspect}")
  end

  def test_mask_to_regex_treats_dot_as_literal
    re = Fbe.mask_to_regex('zold-io/blog.zold.io')
    assert_match(re, 'zold-io/blog.zold.io')
    refute_match(re, 'zold-io/blogXzoldYio')
  end

  def test_mask_to_regex_escapes_other_metacharacters
    re = Fbe.mask_to_regex('foo/bar+baz')
    assert_match(re, 'foo/bar+baz')
    refute_match(re, 'foo/barbaz')
    refute_match(re, 'foo/barrrbaz')
  end

  def test_mask_to_regex_still_expands_wildcard
    re = Fbe.mask_to_regex('zold-io/blog.zold.*')
    assert_match(re, 'zold-io/blog.zold.io')
    assert_match(re, 'zold-io/blog.zold.org')
    refute_match(re, 'zold-io/blogXzoldYio')
  end

  def test_mask_to_regex_exact_match
    re = Fbe.mask_to_regex('zerocracy/judges-action')
    assert_match(re, 'zerocracy/judges-action')
  end

  def test_mask_to_regex_prefix_collision
    re = Fbe.mask_to_regex('zerocracy/judges-action')
    refute_match(re, 'zerocracy/judges-actions')
    refute_match(re, 'zerocracy/judges-action-old')
  end

  def test_mask_to_regex_wildcard
    re = Fbe.mask_to_regex('zerocracy/*')
    assert_match(re, 'zerocracy/fbe')
    assert_match(re, 'zerocracy/judges-action')
  end

  def test_mask_to_regex_case_insensitive
    re = Fbe.mask_to_regex('Zerocracy/Fbe')
    assert_match(re, 'zerocracy/fbe')
  end

  def test_mask_to_regex_is_anchored_at_both_ends
    re = Fbe.mask_to_regex('zerocracy/fbe')
    assert_match(re, 'zerocracy/fbe')
    refute_match(re, 'foo/zerocracy/fbe', 'the regex is not anchored at the start')
    refute_match(re, 'zerocracy/fbe-old', 'the regex is not anchored at the end')
  end

  def test_mask_to_regex_anchors_a_wildcard_mask
    re = Fbe.mask_to_regex('zerocracy/*')
    assert_match(re, 'zerocracy/fbe')
    refute_match(re, 'notzerocracy/fbe', 'the wildcard mask is not anchored at the start')
  end

  def test_mask_to_regex_keeps_both_anchors_case_insensitive
    re = Fbe.mask_to_regex('Zerocracy/Fbe')
    assert_match(re, 'ZEROCRACY/FBE')
    refute_match(re, 'xzerocracy/fbe', 'the case folding drops the start anchor')
    refute_match(re, 'zerocracy/fbex', 'the case folding drops the end anchor')
  end

  def test_mask_to_regex_keeps_the_org_literal_for_a_wildcard_mask
    re = Fbe.mask_to_regex('foo/*')
    assert_match(re, 'foo/bar')
    refute_match(re, 'bar/baz', 'the org of a wildcard mask is not literal')
    refute_match(re, 'foobar/baz', 'the org of a wildcard mask is not anchored')
  end

  def test_mask_to_regex_ignores_a_question_mark_mask
    re = Fbe.mask_to_regex('foo/bar?')
    refute_match(re, 'foo/bar', 'an unescaped ? makes the last character optional')
    refute_match(re, 'foo/ba', 'an unescaped ? makes the last character optional')
    assert_match(re, 'foo/bar?', 'a ? is a literal character in a mask')
  end

  def test_cannot_build_regex_from_mask_without_slash
    e = assert_raises(Fbe::Error) { Fbe.mask_to_regex('zerocracy') }
    assert_includes(e.message, 'zerocracy', 'the mask without a slash is not quoted in the error')
  end

  def test_cannot_build_regex_from_mask_with_empty_repo
    e = assert_raises(Fbe::Error) { Fbe.mask_to_regex('zerocracy/') }
    assert_includes(e.message, 'zerocracy/', 'the mask with an empty repo is not quoted in the error')
  end

  def test_cannot_build_regex_from_mask_with_empty_org
    e = assert_raises(Fbe::Error) { Fbe.mask_to_regex('/fbe') }
    assert_includes(e.message, '/fbe', 'the mask with an empty org is not quoted in the error')
  end

  def test_cannot_build_regex_from_empty_mask
    assert_raises(Fbe::Error) { Fbe.mask_to_regex('') }
  end

  def test_cannot_build_regex_from_mask_with_two_slashes
    e = assert_raises(Fbe::Error) { Fbe.mask_to_regex('zerocracy/a/b') }
    assert_includes(e.message, 'zerocracy/a/b', 'the mask with two slashes is not quoted in the error')
  end

  def test_cannot_build_regex_from_slash_only_mask
    assert_raises(Fbe::Error) { Fbe.mask_to_regex('/') }
  end

  def test_cannot_build_regex_from_mask_with_asterisk_in_org
    e = assert_raises(Fbe::Error) { Fbe.mask_to_regex('zero*/fbe') }
    assert_includes(e.message, 'zero*', 'the org with an asterisk is not quoted in the error')
  end

  def test_cannot_build_regex_from_random_mask_without_slash
    seed = Random.new_seed
    mask = "Ω#{Random.new(seed).rand(1_000_000)}λ"
    assert_raises(Fbe::Error, "the mask #{mask.inspect} is accepted, seed is #{seed}") { Fbe.mask_to_regex(mask) }
  end

  def test_cannot_unmask_repos_with_broken_exclusion_mask
    options = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/tacit,-zerocracy/a/b' })
    assert_raises(Fbe::Error) { Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL) }
  end

  def test_cannot_unmask_repos_with_broken_inclusion_mask
    ['justaword', 'a/b/c', 'yegor256/', '/tacit'].each do |mask|
      options = Judges::Options.new({ 'testing' => true, 'repositories' => mask })
      e =
        assert_raises(Fbe::Error, "the mask #{mask.inspect} is accepted") do
          Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL)
        end
      assert_includes(e.message, "is not in the 'org/repo' format")
    end
  end

  def test_expands_two_wildcard_masks_from_one_successful_owner_listing
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      body: '{}', headers: { 'X-RateLimit-Remaining' => '222' }
    )
    headers = { 'Content-Type' => 'application/json' }
    list = stub_request(:get, 'https://api.github.com/orgs/foo/repos?per_page=100&type=all').to_return(
      { body: '[{"full_name":"foo/core"},{"full_name":"foo/tools"}]', headers: },
      { status: 403 }
    )
    %w[core tools].each do |name|
      stub_request(:get, "https://api.github.com/repos/foo/#{name}").to_return(body: '{"archived":false}', headers:)
    end
    options = Judges::Options.new({ 'repositories' => 'foo/c*,foo/t*' })
    assert_equal(%w[foo/core foo/tools], Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL).sort)
    assert_requested(list, times: 1)
  end

  def test_skips_mask_when_organization_listing_is_forbidden
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/orgs/foo/repos?per_page=100&type=all').to_return(status: 403)
    stub_request(:get, 'https://api.github.com/repos/bar/baz').to_return(
      body: '{"archived":false}', headers: { 'Content-Type' => 'application/json' }
    )
    options = Judges::Options.new({ 'repositories' => 'foo/*,bar/baz' })
    list = Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL)
    assert_equal(['bar/baz'], list, 'the forbidden mask is not skipped')
  end

  def test_keeps_repo_when_archived_check_fails
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(status: 500)
    options = Judges::Options.new({ 'repositories' => 'foo/bar' })
    list = Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL)
    assert_equal(['foo/bar'], list, 'the repo is not kept after a failed archived check')
  end

  def test_drops_repo_that_is_absent
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '222' } }
    )
    stub_request(:get, 'https://api.github.com/repos/foo/bar').to_return(status: 404)
    stub_request(:get, 'https://api.github.com/repos/bar/baz').to_return(
      body: '{"archived":false}', headers: { 'Content-Type' => 'application/json' }
    )
    options = Judges::Options.new({ 'repositories' => 'foo/bar,bar/baz' })
    list = Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL)
    assert_equal(['bar/baz'], list, 'the absent repo is not dropped')
  end

  def test_does_not_raise_off_quota_regardless_of_quota_aware
    WebMock.disable_net_connect!
    stub_request(:get, 'https://api.github.com/rate_limit').to_return(
      { body: '{}', headers: { 'X-RateLimit-Remaining' => '40' } }
    )
    options = Judges::Options.new({ 'repositories' => 'foo/bar' })
    list = Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL, quota_aware: false)
    assert_equal(['foo/bar'], list, 'the repo is not kept when the quota check itself is off-quota')
  end

  def test_mask_to_regex_refuses_nil_mask
    error = assert_raises(Fbe::Error) { Fbe.mask_to_regex(nil) }
    assert_equal('The mask is nil', error.message)
  end

  def test_unmask_repos_refuses_nil_options
    error = assert_raises(Fbe::Error) { Fbe.unmask_repos(options: nil, global: {}, loog: Loog::NULL) }
    assert_equal('The $options is not set', error.message)
  end

  def test_unmask_repos_refuses_nil_global
    opts = Judges::Options.new({ 'repositories' => 'zerocracy/fbe' })
    error = assert_raises(Fbe::Error) { Fbe.unmask_repos(options: opts, global: nil, loog: Loog::NULL) }
    assert_equal('The $global is not set', error.message)
  end

  def test_unmask_repos_refuses_nil_loog
    opts = Judges::Options.new({ 'repositories' => 'zerocracy/fbe' })
    error = assert_raises(Fbe::Error) { Fbe.unmask_repos(options: opts, global: {}, loog: nil) }
    assert_equal('The $loog is not set', error.message)
  end

  def test_mask_to_regex_with_single_character_repo
    regex = Fbe.mask_to_regex('zerocracy/a')
    assert_match(regex, 'zerocracy/a')
    refute_match(regex, 'zerocracy/ab')
  end

  def test_mask_to_regex_with_numbers_in_name
    regex = Fbe.mask_to_regex('zerocracy/repo-42*')
    assert_match(regex, 'zerocracy/repo-42')
    assert_match(regex, 'zerocracy/repo-42-extra')
    refute_match(regex, 'zerocracy/repo-43')
  end

  def test_mask_to_regex_with_dots_and_wildcard
    regex = Fbe.mask_to_regex('zerocracy/repo.v1.*')
    assert_match(regex, 'zerocracy/repo.v1.0')
    assert_match(regex, 'zerocracy/repo.v1.patch')
    refute_match(regex, 'zerocracy/repoXv1Y0')
  end

  def test_live_usage
    skip('Run it only manually, since it touches GitHub API')
    opts = Judges::Options.new({ 'repositories' => 'zerocracy/*,-zerocracy/judges-action,zerocracy/datum' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_predicate(list.size, :positive?)
    assert_includes(list, 'zerocracy/pages-action')
    refute_includes(list, 'zerocracy/judges-action')
    refute_includes(list, 'zerocracy/datum')
  end

  def test_ignores_lone_negation_dash
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/tacit, -' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
  end

  def test_ignores_lone_negation_dash_with_spaces
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => 'yegor256/tacit, -   ' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
  end

  def test_ignores_multiple_empty_negation_dashes
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => '-, yegor256/tacit, -  , -' })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
  end

  def test_lone_negation_with_valid_exclusion_pattern
    opts = Judges::Options.new(
      {
        'testing' => true,
        'repositories' => 'yegor256/tacit, zerocracy/*, -, -zerocracy/judges-action'
      }
    )
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
    refute_includes(list, 'zerocracy/judges-action')
  end

  def test_ignores_lone_negation_dash_with_tabs
    opts = Judges::Options.new({ 'testing' => true, 'repositories' => "yegor256/tacit,\t-\t" })
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
  end

  def test_lone_negation_with_whitespace_around_valid_negation
    opts = Judges::Options.new(
      {
        'testing' => true,
        'repositories' => 'yegor256/tacit, zerocracy/*, -   , - zerocracy/judges-action '
      }
    )
    list = Fbe.unmask_repos(options: opts, global: {}, loog: Loog::NULL)
    assert_includes(list, 'yegor256/tacit')
    refute_includes(list, 'zerocracy/judges-action')
  end

  def test_rejects_an_explicit_empty_repositories_mask
    options = Judges::Options.new({ 'repositories' => '' })
    error = assert_raises(Fbe::Error) { Fbe.unmask_repos(options:, global: {}, loog: Loog::NULL) }
    assert_equal('Repositories mask is empty', error.message)
  end

  def test_repository_wildcard_can_match_zero_characters
    assert_match(Fbe.mask_to_regex('org/foo*'), 'org/foo')
  end

  def test_repository_mask_starts_with_the_entire_owner
    refute_match(Fbe.mask_to_regex('org/x'), 'xorg/x')
  end
end
