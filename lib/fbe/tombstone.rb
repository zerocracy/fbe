# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'securerandom'
require_relative '../fbe'
require_relative 'fb'
require_relative 'if_absent'
require_relative 'overwrite'

# Checks whether an issue is already under a tombstone.
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class Fbe::Tombstone
  # Ctor.
  # @param [Factbase] fb The factbase to use (defaults to Fbe.fb)
  def initialize(fb: Fbe.fb, fid: '_id')
    @fb = fb
    @fid = fid
  end

  # See all issues in the tombstone, as array of numbers.
  # @param [String] where The place, e.g. "github"
  # @param [Integer] repo ID of repository
  # @return [Array<Integer>] IDs of issue
  def issues(where, repo)
    raise(Fbe::Error, 'The type of "where" is not String') unless where.is_a?(String)
    raise(Fbe::Error, 'The type of "repo" is not Integer') unless repo.is_a?(Integer)
    f = @fb.query(
      "(and (eq where '#{where}') (eq what 'tombstone') (eq repository #{repo}) (exists issues))"
    ).each.first
    return [] if f.nil?
    f['issues'].flat_map { |text| range(text).to_a }
  end

  # Put it there.
  # @param [String] where The place, e.g. "github"
  # @param [Integer] repo ID of repository
  # @param [Integer, Array<Integer>] issue ID of issue (or array of them)
  def bury!(where, repo, issue) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    raise(Fbe::Error, 'The type of "where" is not String') unless where.is_a?(String)
    raise(Fbe::Error, 'The type of "repo" is not Integer') unless repo.is_a?(Integer)
    unless issue.is_a?(Integer) || issue.is_a?(Array)
      raise(Fbe::Error, 'The type of "issue" is neither Integer nor Array')
    end
    issue = numbers(issue)
    f =
      Fbe.if_absent(fb: @fb, always: true) do |n|
        n.what = 'tombstone'
        n.where = where
        n.repository = repo
      end
    f.public_send(:"#{@fid}=", SecureRandom.random_number(9_999_999_999_999)) if f[@fid].nil?
    nn = f['issues']&.map do |ii|
      ii.split('-').map do |i|
        Integer(i, 10)
      end.then { |ii| ii.size == 1 ? ii << ii[0] : ii }
    end || []
    issue.each do |i|
      nn << [i, i]
    end
    merged =
      nn.sort.each_with_object([]) do |(a, b), merged|
        if !merged.empty? && merged[-1][0] <= a && a <= merged[-1][1] + 1
          merged[-1][1] = b if b > merged[-1][1]
        else
          merged << [a, b]
        end
      end
    Fbe.overwrite(
      f, 'issues', merged.map { |ii| ii[0] == ii[1] ? ii[0].to_s : "#{ii[0]}-#{ii[1]}" },
      fb: @fb, fid: @fid
    )
  end

  # Is it there?
  # @param [String] where The place, e.g. "github"
  # @param [Integer] repo ID of repository
  # @param [Integer, Array<Integer>] issue ID of issue (or array of them)
  # @return [Boolean] True if it's there
  def has?(where, repo, issue)
    raise(Fbe::Error, 'The type of "where" is not String') unless where.is_a?(String)
    raise(Fbe::Error, 'The type of "repo" is not Integer') unless repo.is_a?(Integer)
    unless issue.is_a?(Integer) || issue.is_a?(Array)
      raise(Fbe::Error, 'The type of "issue" is neither Integer nor Array')
    end
    issue = numbers(issue)
    f = @fb.query(
      "(and (eq where '#{where}') (eq what 'tombstone') (eq repository #{repo}) (exists issues))"
    ).each.first
    return false if f.nil?
    return false if issue.empty?
    return f['issues'].any? { |text| range(text).cover?(issue.first) } if issue.one?
    covers?(f['issues'], issue.sort)
  end

  private

  def covers?(stored, wanted)
    at = 0
    stored.map { |text| range(text) }.sort_by(&:begin).each do |span|
      return false if wanted[at] < span.begin
      at += 1 while at < wanted.size && span.cover?(wanted[at])
      return true if at == wanted.size
    end
    false
  end

  def range(text)
    a, b = text.split('-').map { |i| Integer(i, 10) }
    a..(b || a)
  end

  def numbers(issue)
    list = issue.is_a?(Array) ? issue : [issue]
    list.each do |i|
      next if i.is_a?(Integer) && i.positive?
      raise(Fbe::Error, "The issue #{i.inspect} is not a positive Integer")
    end
  end
end
