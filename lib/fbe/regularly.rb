# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'tago'
require_relative '../fbe'
require_relative 'fb'

# Run the block provided every X days based on PMP configuration.
#
# Executes a block periodically based on PMP (Project Management Plan) settings.
# The block will only run if it hasn't been executed within the specified interval.
# Creates a fact recording when the judge was last run.
#
# @param [String] area The name of the PMP area
# @param [String] p_every_days PMP property name for interval (defaults to 7 days if not in PMP)
# @param [String] p_since_days PMP property name for since period (defaults to 28 days if not in PMP)
# @param [Factbase] fb The factbase (defaults to Fbe.fb)
# @param [String] judge The name of the judge (uses $judge global)
# @param [Loog] loog The logging facility (uses $loog global)
# @yield [Factbase::Fact] Fact to populate with judge execution details
# @return [nil] Nothing
# @raise [Fbe::Error] If required parameters or globals are nil
# @note Skips execution if judge was run within the interval period
# @note The 'since' property is added to the fact when p_since_days is provided
# @example Run a cleanup task every 3 days
#   Fbe.regularly('cleanup', 'days_between_cleanups', 'cleanup_history_days') do |f|
#     f.total_cleaned = cleanup_old_records
#     # PMP might have: days_between_cleanups=3, cleanup_history_days=30
#   end
def Fbe.regularly(area, p_every_days, p_since_days = nil, fb: Fbe.fb, judge: $judge, loog: $loog, &) # rubocop:disable Metrics/AbcSize
  { 'area' => area, 'p_every_days' => p_every_days, 'fb' => fb }.each do |name, value|
    raise(Fbe::Error, "The #{name} is nil") if value.nil?
  end
  raise(Fbe::Error, 'The $judge is not set') if judge.nil?
  raise(Fbe::Error, 'The $loog is not set') if loog.nil?
  raise(Fbe::Error, 'A block is required by regularly') unless block_given?
  pmp = fb.query("(and (eq what 'pmp') (eq area '#{area.gsub("'", "\\\\'")}'))").each.to_a
  interval = pmp.filter_map { |f| f[p_every_days]&.first }.first || 7
  fb.txn do |fbt|
    recent = fbt.query(
      "(and
        (eq what 'regularly')
        (eq judge '#{judge.gsub("'", "\\\\'")}')
        (gt when (minus (to_time (env 'TODAY' '#{Time.now.utc.iso8601}')) '#{(interval * 86_400).round} seconds')))"
    ).each.first
    if recent
      loog.info(
        "#{judge} statistics were collected #{recent.when.ago} ago, " \
        "skipping now (we run it every #{interval} days)"
      )
      next
    end
    loog.info("#{judge} statistics weren't collected for the last #{interval} days")
    f = fbt.insert
    f.what = 'regularly'
    f.judge = judge
    f.when = Time.now
    unless p_since_days.nil?
      days = pmp.filter_map { |f| f[p_since_days]&.first }.first || 28
      since = Time.now - (days * 24 * 60 * 60)
      f.since = since
    end
    yield(f)
  end
  nil
end
