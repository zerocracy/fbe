# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'time'
require_relative '../../fbe'
require_relative '../fake_octokit'

# Positive creation-date qualifiers required by every result of a search.
class Fbe::FakeOctokit::Created
  def initialize(query)
    depth = 0
    terms =
      query.scan(/"(?:\\.|[^"\\])*"|[()]|[^\s()"]+/).select do |word|
        depth += 1 if word == '('
        top = depth.zero?
        depth -= 1 if word == ')'
        top
      end
    @checks = []
    return if terms.include?('OR')
    @checks = terms.grep(/\Acreated:/).flat_map { |word| bounds(word.delete_prefix('created:')) }
  end

  def include?(moment)
    @checks.all? do |operator, limit|
      moment && (limit.is_a?(Date) ? moment.getutc.to_date : moment).public_send(operator, limit)
    end
  end

  private

  def bounds(value)
    limits =
      if value.include?('..')
        first, last = value.split('..', 2)
        [[:>=, first], [:<=, last]]
      else
        match = /\A(<=|>=|<|>)?(.+)\z/.match(value)
        return [] unless match
        [[(match[1] || '==').to_sym, match[2]]]
      end
    limits.filter_map do |operator, text|
      next if text == '*'
      [operator, instant(text)]
    end
  rescue ArgumentError
    []
  end

  def instant(text)
    return Date.iso8601(text) unless text.include?('T')
    Time.iso8601(text.match?(/(?:Z|[+-]\d\d:\d\d)\z/) ? text : "#{text}Z")
  end
end
