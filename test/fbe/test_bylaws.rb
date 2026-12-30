# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'loog'
require 'tmpdir'
require 'yard'
require_relative '../../lib/fbe/award'
require_relative '../../lib/fbe/bylaws'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024 Yegor Bugayenko
# License:: MIT
class TestBylaws < Fbe::Test
  def test_review_does_not_call_comments_of_all_reviewers_yours
    greeting = Fbe::Award.new(Fbe.bylaws['code-review-was-rewarded']).bill(hoc: 600, comments: 24, self: 0).greeting
    assert_includes(greeting, 'made during the review', greeting)
    refute_includes(greeting, 'that you have made', greeting)
  end

  def test_rejects_negative_revert_count
    bylaw = Fbe::Award::Bylaw.new
    assert_raises(Fbe::Error) { bylaw.revert(-1) }
  end

  def test_markdown_example_matches_output
    YARD.parse(File.expand_path('../../lib/fbe/award.rb', __dir__))
    example = YARD::Registry.at('Fbe::Award::Bylaw#markdown').tag(:example).text
    bylaw = Fbe::Award::Bylaw.new
    bylaw.intro('This bylaw rewards code contributions')
    bylaw.line('award **50** points')
    assert_equal(example.lines.last.strip.delete_prefix('#=> "').delete_suffix('"'), bylaw.markdown)
  end

  def test_simple
    laws = Fbe.bylaws
    assert_operator(laws.size, :>, 1)
    refute_nil(laws['published-release-was-rewarded'])
  end

  def test_apostrophes_are_not_double_escaped
    Fbe.bylaws.each do |title, formula|
      markdown = Fbe::Award.new(formula).bylaw.markdown
      refute_match(
        /\\'/,
        markdown,
        "Bylaw #{title.inspect} contains a backslash-escaped apostrophe in: #{markdown.inspect}"
      )
    end
  end

  def test_size_bonus_just_above_the_contribution_bonus_floor
    award = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(21, award.bill(hoc: 101, comments: 5, reviews: 1).points)
  end

  def test_second_size_penalty_above_the_contribution_reward_floor
    award = Fbe::Award.new(Fbe.bylaws(love: 4)['code-contribution-was-rewarded'])
    assert_equal(8, award.bill(hoc: 850, comments: 5, reviews: 1).points)
  end

  def test_contribution_bylaw_explains_the_recipient_and_second_size_penalty
    markdown = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded']).bylaw.markdown
    assert_includes(markdown, 'When a code contribution is made, the author receives a bonus')
    assert_includes(markdown, 'deduct **16** points if more than **800**')
  end

  def test_comments_penalty_counts_above_the_threshold
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(
      a.bill({ hoc: 150, comments: 8, reviews: 1 }).points - 8,
      a.bill({ hoc: 150, comments: 48, reviews: 1 }).points
    )
  end

  def test_few_comments_text_excludes_silent_review
    md = Fbe::Award.new(Fbe.bylaws['code-review-was-rewarded']).bylaw.markdown
    assert_includes(md, 'comments made during review, but at least one', md)
  end

  def test_hoc_threshold_is_not_a_cliff
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    below = a.bill({ hoc: 199, comments: 0, reviews: 1 }).points
    above = a.bill({ hoc: 200, comments: 0, reviews: 1 }).points
    assert_operator(below - above, :<=, 8, "one extra hit-of-code costs #{below - above} points")
  end

  def test_check_all_bills
    awards = {
      'published-release-was-rewarded' => {
        { hoc: 0, contributors: 1 } => 24,
        { hoc: 10, contributors: 1 } => 24,
        { hoc: 100, contributors: 1 } => 24,
        { hoc: 500, contributors: 1 } => 29,
        { hoc: 1_000, contributors: 1 } => 32,
        { hoc: 10_000, contributors: 1 } => 32,
        { hoc: 30_000, contributors: 1 } => 32
      },
      'resolved-bug-was-rewarded' => {
        { hours: 1, self: 0 } => 16,
        { hours: 48, self: 0 } => 6,
        { hours: 80, self: 0 } => 5,
        { hours: 300, self: 0 } => 4,
        { hours: 3_000, self: 0 } => 4,
        { hours: 30_000, self: 0 } => 4,
        { hours: 1, self: 1 } => 4
      },
      'push-to-master-was-punished' => {
        {} => -16
      },
      'code-review-was-rewarded' => {
        { hoc: 0, comments: 0, self: 0 } => 4,
        { hoc: 3, comments: 0, self: 0 } => 4,
        { hoc: 78, comments: 7, self: 0 } => 12,
        { hoc: 120, comments: 4, self: 0 } => 4,
        { hoc: 600, comments: 1, self: 0 } => 8,
        { hoc: 500, comments: 40, self: 0 } => 24,
        { hoc: 5_000, comments: 100, self: 0 } => 24,
        { hoc: 100, comments: 50, self: 1 } => -12,
        { hoc: 10_000, comments: 200, self: 1 } => -12
      },
      'code-contribution-was-rewarded' => {
        { hoc: 0, comments: 0, reviews: 0 } => 4,
        { hoc: 3, comments: 0, reviews: 0 } => 4,
        { hoc: 78, comments: 0, reviews: 0 } => 4,
        { hoc: 78, comments: 1, reviews: 0 } => 4,
        { hoc: 50, comments: 15, reviews: 0 } => 4,
        { hoc: 50, comments: 25, reviews: 0 } => 4,
        { hoc: 180, comments: 7, reviews: 2 } => 24,
        { hoc: 199, comments: 8, reviews: 3 } => 24,
        { hoc: 150, comments: 5, reviews: 1 } => 24,
        { hoc: 500, comments: 25, reviews: 2 } => 18,
        { hoc: 99, comments: 6, reviews: 1 } => 16,
        { hoc: 200, comments: 0, reviews: 1 } => 24,
        { hoc: 201, comments: 0, reviews: 1 } => 18,
        { hoc: 542, comments: 0, reviews: 1 } => 18,
        { hoc: 799, comments: 0, reviews: 1 } => 18,
        { hoc: 800, comments: 0, reviews: 1 } => 18,
        { hoc: 801, comments: 0, reviews: 1 } => 4,
        { hoc: 1_500, comments: 3, reviews: 0 } => 4,
        { hoc: 15_000, comments: 40, reviews: 0 } => 4
      },
      'bug-report-was-rewarded' => {
        {} => 12
      },
      'enhancement-suggestion-was-rewarded' => {
        {} => 12
      },
      'dud-was-punished' => {
        {} => -16
      },
      'bad-branch-name-was-punished' => {
        {} => -12
      },
      'long-pull-was-punished' => {
        {} => -8
      }
    }
    awards.each do |title, pairs|
      formula = Fbe.bylaws[title]
      refute_nil(formula, title)
      a = Fbe::Award.new(formula)
      help = [
        "  '#{title.tr('_', '-')}' => {\n    ",
        pairs.map do |args, _|
          [
            '{',
            args.empty? ? '' : "#{args.map { |k, v| " #{k}: #{v.to_s.gsub(/(?<!^)([0-9]{3})$/, '_\1')}" }.join(',')} ",
            "} => #{a.bill(args).points}"
          ].join
        end.join(",\n    "),
        "\n  },"
      ].join
      pairs.each do |args, points|
        b = a.bill(args)
        next if b.points == points
        raise(
          Fbe::Error,
          "Wrong reward of #{b.points} points from #{title}, " \
          "while #{points} expected (#{args}): #{b.greeting}\n\n#{help}"
        )
      end
    end
  end

  def test_never_renders_a_negative_number_in_the_text
    Fbe.bylaws(anger: 2, love: 2, paranoia: 2).each do |title, formula|
      md = Fbe::Award.new(formula).bylaw.markdown
      assert_empty(md.scan(/\*\*-[0-9.]+\*\*/), "The text of '#{title}' states a negative number: #{md}")
    end
  end

  def test_never_exposes_a_bare_set_in_the_text
    Fbe.bylaws.each do |title, formula|
      md = Fbe::Award.new(formula).bylaw.markdown
      refute_includes(md, 'set _', "The text of '#{title}' exposes an internal variable: #{md}")
    end
  end

  def test_bug_fix_bill_limits_the_delay_deduction
    award = Fbe::Award.new(Fbe.bylaws['resolved-bug-was-rewarded'])
    assert_includes(award.bill(hours: 3000, self: 0).greeting, '-20 for 125 days of delay')
  end

  def test_bug_fix_bill_deducts_the_self_report_fee
    award = Fbe::Award.new(Fbe.bylaws(anger: 1)['resolved-bug-was-rewarded'])
    assert_equal(8, award.bill(hours: 1, self: 1).points)
  end

  def test_bug_fix_bill_caps_a_reward_that_would_exceed_sixteen
    award = Fbe::Award.new(Fbe.bylaws(love: 3)['resolved-bug-was-rewarded'])
    assert_equal(16, award.bill(hours: 1, self: 0).points)
  end

  def test_bug_fix_bylaw_explains_the_recipient_and_delay_limit
    markdown = Fbe::Award.new(Fbe.bylaws['resolved-bug-was-rewarded']).bylaw.markdown
    assert_includes(markdown, 'When a bug is resolved, the person who was assigned to it receives a bonus')
    assert_includes(markdown, 'for each day of delay, but no more than **20** points')
  end

  def test_resolved_bug_best_case_reaches_the_stated_cap
    formula = Fbe.bylaws(anger: 2, love: 2, paranoia: 2)['resolved-bug-was-rewarded']
    a = Fbe::Award.new(formula)
    md = a.bylaw.markdown
    assert_includes(md, 'not larger than **16** points', md)
    assert_equal(16, a.bill({ hours: 1, self: 0 }).points)
  end

  def test_code_contribution_charges_missing_review_above_floor
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(8, a.bill({ hoc: 150, comments: 0, reviews: 0 }).points, 'missing review is not charged 16 points')
  end

  def test_code_contribution_charges_missing_review_at_any_hits_of_code
    seed = Random.new_seed
    hoc = Random.new(seed).rand(100..159)
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(
      16, a.bill({ hoc:, comments: 0, reviews: 1 }).points - a.bill({ hoc:, comments: 0, reviews: 0 }).points,
      "missing review of #{hoc} hits-of-code is not charged 16 points (seed: #{seed})"
    )
  end

  def test_code_contribution_charges_few_hits_of_code_above_floor
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(8, a.bill({ hoc: 15, comments: 0, reviews: 1 }).points, 'few hits-of-code are not charged 8 points')
  end

  def test_code_contribution_caps_comment_penalty
    seed = Random.new_seed
    comments = Random.new(seed).rand(88..1_000)
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(
      8, a.bill({ hoc: 150, comments:, reviews: 1 }).points,
      "penalty for #{comments} comments is not capped at 16 points (seed: #{seed})"
    )
  end

  def test_code_contribution_charges_comments_at_their_floor
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(20, a.bill({ hoc: 150, comments: 28, reviews: 1 }).points, 'penalty for 28 comments is not 4 points')
  end

  def test_code_contribution_skips_comment_penalty_under_its_floor
    seed = Random.new_seed
    comments = Random.new(seed).rand(9..27)
    a = Fbe::Award.new(Fbe.bylaws['code-contribution-was-rewarded'])
    assert_equal(
      24, a.bill({ hoc: 150, comments:, reviews: 1 }).points,
      "#{comments} comments are charged under the floor of 4 points (seed: #{seed})"
    )
  end

  def test_strips_the_literal_template_suffix
    seed = Random.new_seed
    random = Random.new(seed)
    stem = Array.new(random.rand(1..40)) { random.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{stem}.fe.liquid")
      File.write(file, '(award)')
      Dir.stub(:[], [file]) do
        assert_equal(
          [stem], Fbe.bylaws(anger: 2, love: 2, paranoia: 2).keys,
          "Bylaw name is not the template name without its suffix, seed #{seed}"
        )
      end
    end
  end

  def test_keeps_a_suffix_that_only_resembles_the_template_one
    seed = Random.new_seed
    random = Random.new(seed)
    name = "#{Array.new(random.rand(1..40)) { random.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join}.fe-liquid"
    Dir.mktmpdir do |dir|
      file = File.join(dir, name)
      File.write(file, '(award)')
      Dir.stub(:[], [file]) do
        assert_equal(
          [name], Fbe.bylaws(anger: 2, love: 2, paranoia: 2).keys,
          "Bylaw name is cut by a suffix that is not the literal template one, seed #{seed}"
        )
      end
    end
  end

  def test_strips_the_template_suffix_only_at_the_very_end
    seed = Random.new_seed
    random = Random.new(seed)
    stem = Array.new(random.rand(1..40)) { random.rand(0x400..0x4ff).chr(Encoding::UTF_8) }.join
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{stem}.fe.liquid\n#{stem}.fe.liquid")
      File.write(file, '(award)')
      Dir.stub(:[], [file]) do
        assert_equal(
          ["#{stem}.fe.liquid\n#{stem}"], Fbe.bylaws(anger: 2, love: 2, paranoia: 2).keys,
          "Bylaw name is stripped of a suffix that does not end the file name, seed #{seed}"
        )
      end
    end
  end

  def test_returns_s_expressions
    Fbe.bylaws.each_value do |formula|
      assert_match(/\A\(award\b/, formula.strip)
    end
  end

  def test_rejects_non_integer_levels
    values = ['2', nil]
    %i[anger love paranoia].each do |name|
      values.each do |value|
        error =
          assert_raises(Fbe::Error) do
            Fbe.bylaws(**{ name => value })
          end
        assert_includes(error.message, "'#{name}'")
        assert_includes(error.message, 'must be an Integer')
      end
    end
  end

  def test_rejects_anger_and_love_outside_their_interval
    [-1, 5].product(%i[anger love]).each do |value, name|
      error = assert_raises(Fbe::Error, "#{name}=#{value} was accepted") { Fbe.bylaws(**{ name => value }) }
      assert_includes(error.message, "The '#{name}' must be in the [0..4] interval", 'the error is wrong')
      assert(error.message.end_with?(": #{value}"), 'the error does not show the value')
    end
  end

  def test_rejects_paranoia_outside_its_interval
    [0, 5].each do |value|
      error = assert_raises(Fbe::Error, "paranoia=#{value} was accepted") { Fbe.bylaws(paranoia: value) }
      assert_includes(error.message, "The 'paranoia' must be in the [1..4] interval", 'the error is wrong')
      assert(error.message.end_with?(": #{value}"), 'the error does not show the value')
    end
  end

  def test_accepts_lowest_edges_of_intervals
    bylaws = Fbe.bylaws(anger: 0, love: 0, paranoia: 1)
    refute_empty(bylaws, 'the lowest levels gave no bylaws')
  end

  def test_accepts_highest_edges_of_intervals
    refute_empty(Fbe.bylaws(anger: 4, love: 4, paranoia: 4), 'the highest levels gave no bylaws')
  end

  def test_accepts_mixed_edges_of_intervals
    refute_empty(Fbe.bylaws(anger: 4, love: 0, paranoia: 1), 'the mixed edges gave no bylaws')
    refute_empty(Fbe.bylaws(anger: 0, love: 4, paranoia: 4), 'the other mixed edges gave no bylaws')
  end
end
