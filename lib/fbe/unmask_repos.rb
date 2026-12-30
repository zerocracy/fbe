# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'faraday'
require 'joined'
require 'octokit'
require_relative '../fbe'
require_relative 'octo'
require_relative 'over'

# Converts a repository mask pattern to a regular expression.
#
# @example Basic wildcard matching
#   Fbe.mask_to_regex('zerocracy/*')
#   # => /\Azerocracy\/.*\z/i
#
# @example Specific repository (no wildcard)
#   Fbe.mask_to_regex('zerocracy/fbe')
#   # => /\Azerocracy\/fbe\z/i
#
# @param [String] mask Repository mask in format 'org/repo' where repo can contain '*'
# @return [Regexp] Case-insensitive regular expression for matching repositories
# @raise [Fbe::Error] If the mask is nil, not in 'org/repo' format, or the organization part contains asterisk
def Fbe.mask_to_regex(mask)
  raise(Fbe::Error, 'The mask is nil') if mask.nil?
  raise(Fbe::Error, "Mask #{mask.inspect} is not in the 'org/repo' format") unless mask.match?(%r{\A[^/]+/[^/]+\z})
  org, repo = mask.split('/')
  raise(Fbe::Error, "Org '#{org}' can't have an asterisk") if org.include?('*')
  Regexp.compile("\\A#{Regexp.escape(org)}/#{Regexp.escape(repo).gsub('\\*', '.*')}\\z", Regexp::IGNORECASE)
end

# Resolves repository masks to actual GitHub repository names.
#
# Takes a comma-separated list of repository masks from options and expands
# wildcards by querying GitHub API. Supports inclusion and exclusion patterns.
# Archived repositories are automatically filtered out.
#
# @example Basic usage with wildcards
#   # options.repositories = "zerocracy/fbe,zerocracy/ab*"
#   repos = Fbe.unmask_repos
#   # => ["zerocracy/fbe", "zerocracy/abc", "zerocracy/abcd"]
#
# @example Using exclusion patterns
#   # options.repositories = "zerocracy/*,-zerocracy/private*"
#   repos = Fbe.unmask_repos
#   # Returns all zerocracy repos except those starting with 'private'
#
# @example Empty result handling
#   # options.repositories = "nonexistent/*"
#   Fbe.unmask_repos  # Raises error: "No repos found matching: nonexistent/*"
#
# @param [Judges::Options] options Options containing 'repositories' field with masks
# @param [Hash] global Global cache for storing API responses
# @param [Loog] loog Logger for debug output
# @param [Time] epoch When the entire update started
# @param [Time] kickoff When the particular judge started
# @param [Boolean] quota_aware Should we stop if quota is off?
# @param [Boolean] lifetime_aware Should we stop if lifetime is over?
# @param [Boolean] timeout_aware Should we stop if timeout is over?
# @return [Array<String>, nil] Shuffled list of repository full names (e.g., 'org/repo') when
#   no block is given; +nil+ when a block is given and the initial run-budget check
#   (Fbe.over?) stops before the first repository is yielded
# @yield [String] Repository full name (e.g., 'org/repo'), yielded one by one when a block
#   is given; in this mode the method iterates instead of being used for the returned list
# @yieldparam [String] repo Repository full name (e.g., 'org/repo')
# @raise [Fbe::Error] If a mask is not in the 'org/repo' format or no repositories match
# @note Exclusion patterns must start with '-' (e.g., '-org/pattern*')
# @note Results are shuffled to distribute load when processing
# @note A mask whose expansion fails on GitHub is skipped, an absent repository is dropped,
#   and a repository whose archived status can't be read is treated as not archived
def Fbe.unmask_repos( # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
  options: $options, global: $global, loog: $loog, epoch: $epoch || Time.now, kickoff: $kickoff || Time.now,
  quota_aware: true, lifetime_aware: true, timeout_aware: true
)
  raise(Fbe::Error, 'The $options is not set') if options.nil?
  raise(Fbe::Error, 'The $global is not set') if global.nil?
  raise(Fbe::Error, 'The $loog is not set') if loog.nil?
  raise(Fbe::Error, 'Repositories mask is not specified') unless options.repositories
  raise(Fbe::Error, 'Repositories mask is empty') if options.repositories.empty?
  return if block_given? && Fbe.over?(
    global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:
  )
  repos = []
  archived = {}
  octo = Fbe.octo(loog:, global:, options:)
  masks = (options.repositories || '').split(',')
  masks.map!(&:strip)
  masks.reject!(&:empty?)
  listings = {}
  masks.reject { |m| m.start_with?('-') }.each do |mask|
    re = Fbe.mask_to_regex(mask)
    unless mask.include?('*')
      repos << mask
      next
    end
    org = mask.split('/')[0]
    list = listings[org.downcase] ||=
      begin
        octo.organization_repositories(org, type: 'all')
      rescue Octokit::NotFound
        octo.repositories(org)
      end
    list.each do |r|
      next unless re.match?(r[:full_name])
      repos << r[:full_name]
      archived[r[:full_name].downcase] = r[:archived]
    end
  rescue Octokit::Deprecated, Octokit::Forbidden, Octokit::NotFound, Octokit::ServerError,
    Octokit::Unauthorized, Faraday::ConnectionFailed, Faraday::TimeoutError, Fbe::OffQuota => e
    loog.warn("Cannot expand the mask #{mask.inspect}, skipping it: #{e.message}")
  end
  masks.select { |m| m.start_with?('-') }.each do |mask|
    pattern = mask[1..].strip
    next if pattern.empty?
    re = Fbe.mask_to_regex(pattern)
    repos.reject! { |r| re.match?(r) }
  end
  repos.uniq!(&:downcase)
  repos.reject! do |repo|
    archived.fetch(repo.downcase) { octo.repository(repo)[:archived] }
  rescue Octokit::NotFound => e
    loog.warn("Repository #{repo.inspect} is absent, dropping it: #{e.message}")
    true
  rescue Octokit::Deprecated, Octokit::Forbidden, Octokit::ServerError, Octokit::Unauthorized,
    Faraday::ConnectionFailed, Faraday::TimeoutError, Fbe::OffQuota => e
    loog.warn("Cannot tell whether #{repo.inspect} is archived, assuming it is not: #{e.message}")
    false
  end
  raise(Fbe::Error, "No repos found matching: #{options.repositories.inspect}") if repos.empty?
  repos.shuffle!
  loog.debug("Scanning #{repos.size} repositories: #{repos.joined}...")
  return repos unless block_given?
  repos.each do |repo|
    break if Fbe.over?(global:, options:, loog:, epoch:, kickoff:, quota_aware:, lifetime_aware:, timeout_aware:)
    yield(repo)
  end
end
