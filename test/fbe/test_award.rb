# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'loog'
require_relative '../../lib/fbe/award'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024 Yegor Bugayenko
# License:: MIT
class TestAward < Fbe::Test
  def test_term_quotes_string_operands
    query = '(give (times loc 5) "for LoC")'
    term = Factbase::Syntax.new(query).to_term
    term.redress!(Fbe::Award::BTerm)
    assert_equal(query, term.to_s)
  end

  def test_failure_quotes_string_operands
    error =
      assert_raises(Fbe::Error) do
        Fbe::Award.new('(award (give (times loc 5) "for LoC"))').bill
      end
    assert_includes(error.message, 'Failure in (give (times loc 5) "for LoC"):')
  end

  def test_simple
    a = Fbe::Award.new(
      '
      (award
        (explain "When a bug is resolved by the person who was assigned to it, a reward is granted to this person")
        (in hours "hours passed between bug reported and closed")
        (let max 36)
        (let basis 30)
        (give basis "as a basis")
        (let fee 10)
        (aka
          (set b1
            (if
              (and
                (lt hours max)
                (not (eq hours 0)))
              fee 0))
          (give b1 "for resolving the bug in ${hours} (<${max}) hours")
          "add +${fee} if it was resolved in less than ${max} hours")
        (set days (div hours 24))
        (set b2 (times days -1))
        (let worst -20)
        (set b2 (max b2 worst))
        (let at_least -5)
        (set b2 (if (lt b2 at_least) b2 0))
        (set b2 (between b2 3 120))
        (give b2 "for holding the bug open for too long (${days} days)"))
      ',
      judge: '', global: {}, loog: Loog::NULL, options: nil
    )
    b = a.bill(hours: 10)
    assert_operator(b.points, :<=, 100)
    assert_operator(b.points, :>=, 5)
    assert_equal(40, b.points)
    g = b.greeting
    [
      'You\'ve earned +40 points for this',
      '+10 for resolving the bug in 10',
      'bug in 10 (<36) hours',
      '+30 as a basis'
    ].each { |t| assert_includes(g, t, g) }
    md = a.bylaw.markdown
    [
      'First, assume that _hours_ is hours',
      ', and award _b₂_'
    ].each { |t| assert_includes(md, t, md) }
  end

  def test_bylaw_markdown_skips_whitespace_only_intro
    bylaw = Fbe::Award::Bylaw.new
    bylaw.intro('   ')
    bylaw.line('award **1** point')
    md = bylaw.markdown
    refute_match(/\A \./, md, md)
    refute_includes(md, ' . ', md)
    assert_includes(md, "Here is how it's calculated:", md)
  end

  def test_let_publishes_the_value_of_an_expression
    md = Fbe::Award.new(
      '(award (explain "t") (let x (plus 2 3)) (aka (give 1 "for x=${x}") "award ${x} points"))'
    ).bylaw.markdown
    assert_includes(md, 'award **5** points', md)
  end

  def test_some_terms
    {
      '(let x 25)' => 0,
      '(award (give (times 5 0.25 "fun")))' => 1,
      '(award (give 25 "for being a good boy"))' => 25,
      '(award (give (between 42 -10 -50) "empty"))' => 42,
      '(award (give (between -3 -10 -50) "empty"))' => 0,
      '(award (give (between -100 -50 -10) "empty"))' => -50
    }.each do |q, v|
      a = Fbe::Award.new(q)
      assert_equal(v, a.bill.points, q)
    end
  end

  def test_uses_singular_point_for_totals_with_magnitude_one
    [[1], [-1], [2, -1], [2, -3]].each do |values|
      bill = Fbe::Award::Bill.new
      values.each { |value| bill.line(value, 'for work') }
      assert_match(/earned [+-]1 point(?:\.| for this:)/, bill.greeting, values.inspect)
    end
  end

  def test_some_greetings
    {
      '(award (give (times 7 0.25 "fun")))' => 'You\'ve earned +2 points. ',
      '(award (give (times 5 0.25 "fun")))' => 'You\'ve earned +1 point. ',
      '(award (give 25 "for being a good boy"))' => 'You\'ve earned +25 points. ',
      '(award (let x 0.1) (set b (times x 14)) (give b "fun"))' => 'You\'ve earned +1 point. '
    }.each do |q, v|
      a = Fbe::Award.new(q)
      assert_equal(v, a.bill.greeting, q)
    end
  end

  def test_must_not_give_anything_when_too_small_value
    {
      '(award (give (between 0 5 20)))' => 0,
      '(award (give (between 13 5 20)))' => 13,
      '(award (give (between 3 5 20)))' => 0,
      '(award (give (between 25 5 20)))' => 20,
      '(award (give (between 0 -10 -30)))' => 0,
      '(award (give (between -2 -10 -30)))' => 0,
      '(award (give (between -15 -10 -30)))' => -15,
      '(award (give (between -50 -10 -30)))' => -30,
      '(award (give (between -4 5 8)))' => 0,
      '(award (give (between -6 5 8)))' => -6,
      '(award (give (between -9 5 8)))' => -8
    }.each do |q, v|
      a = Fbe::Award.new(q)
      assert_equal(v, a.bill.points, q)
    end
  end

  def test_some_policies
    {
      '(award (let x_a 25) (set z (plus x_a 1)) (give z "..."))' =>
        'First, let _x-a_ be equal to **25**. Then, set _z_ to _x-a_ + **1**, and award _z_.',
      '(award (aka (let x 17) (give x "hey") "add ${x} when necessary"))' =>
        'Just add **17** when necessary'
    }.each do |q, t|
      md = Fbe::Award.new(q).bylaw.markdown
      assert_includes(md, t, md)
    end
  end

  def test_renders_each_operator_in_the_bylaw
    {
      '(lt a 5)' => '_a_ < **5**',
      '(gt a 5)' => '_a_ > **5**',
      '(eq a 5)' => '_a_ = **5**',
      '(times a 2)' => '_a_ × **2**',
      '(minus a 3)' => '_a_ - **3**',
      '(max a 3)' => 'maximum of _a_ and **3**',
      '(or (eq a 1) (eq a 2))' => '_a_ = **1** or _a_ = **2**',
      '(if (lt a 5) 1 2)' => 'if _a_ < **5** then **1** else **2**',
      '(total)' => 'set _z_ to total,'
    }.each do |e, t|
      md = Fbe::Award.new("(award (set z #{e}) (give z \"x\"))").bylaw.markdown
      assert_includes(md, t, e)
    end
  end

  def test_aka_with_explain_keeps_earlier_lines
    a = Fbe::Award.new(
      '(award (give 1 "for the first thing") ' \
      '(aka (explain "some intro") (give 5 "for the second thing") "summary of the aka"))'
    )
    md = a.bylaw.markdown
    assert_includes(md, 'award **1**', md)
    assert_includes(md, 'summary of the aka', md)
  end

  def test_explain_inside_aka_does_not_wipe_top_level_intro
    a = Fbe::Award.new('(award (explain "TOP INTRO") (aka (explain "INNER") (give 5 "y") "summary"))')
    md = a.bylaw.markdown
    assert_includes(md, 'TOP INTRO', md)
    refute_includes(md, 'INNER', md)
  end

  def test_between_in_bylaw_markdown
    a = Fbe::Award.new('(award (set b (between x 3 120)) (give b "test"))')
    md = a.bylaw.markdown
    assert_includes(
      md,
      '_x_ clamped by absolute value between **3** and **120**, or 0 if its absolute value is smaller than both',
      md
    )
  end

  def test_bylaw_markdown_keeps_unrelated_step_apart_from_award
    a = Fbe::Award.new('(award (in x "the input") (set d (div x 24)) (give 8 "b") (set b (plus d 1)) (give b "bonus"))')
    assert_equal(
      "Here is how it's calculated: First, assume that _x_ is the input. " \
      'Then, set _d_ to _x_ ÷ **24**. Then, award **8**. Then, set _b_ to _d_ + **1**, and award _b_.',
      a.bylaw.markdown
    )
  end

  def test_lines_add_up_to_the_total
    b = Fbe::Award.new('(award (give 12 "as a basis") (give 7.6 "for comments"))').bill
    g = b.greeting
    assert_equal(20, b.points, g)
    assert_equal("You've earned +20 points for this: +12 as a basis; +8 for comments. ", g)
  end

  def test_rounds_the_sum_once
    bill = Fbe::Award::Bill.new
    bill.line(0.5, 'first')
    bill.line(0.5, 'second')
    assert_equal(1, bill.points)
  end

  def test_reads_total_before_rounding
    b = Fbe::Award.new('(award (give 0.4 "as a basis") (set t (total)) (give t "for the same again"))').bill
    assert_equal(1, b.points, "total was rounded before the second line read it: #{b.greeting}")
  end

  def test_tops_up_to_the_minimum_exactly
    b =
      Fbe::Award.new(
        '(award (give 8 "as a basis") (give -12.5 "for delay") ' \
        '(set least (if (lt (total) 4) (minus 4 (total)) 0)) (give least "at least"))'
      ).bill
    assert_equal(4, b.points, "floor did not land on the minimum: #{b.greeting}")
  end

  def test_prints_floor_lines_that_add_up_to_the_total
    g =
      Fbe::Award.new(
        '(award (give 8 "as a basis") (give -12.5 "for delay") ' \
        '(set least (if (lt (total) 4) (minus 4 (total)) 0)) (give least "at least"))'
      ).bill.greeting
    assert_equal(
      "You've earned +4 points for this: +8 as a basis; -13 for delay; +9 at least. ", g,
      'printed lines do not add up'
    )
  end

  def test_shorten_when_one_number
    g = Fbe::Award.new('(award (give 23 "for love"))').bill.greeting
    assert_equal('You\'ve earned +23 points. ', g, g)
  end

  def test_shorten_when_nothing
    g = Fbe::Award.new('(award (give 0 "for none"))').bill.greeting
    assert_equal('You\'ve earned nothing. ', g, g)
  end

  def test_bill_raises_on_undefined_var
    a = Fbe::Award.new('(award (give 10 "test ${missing}"))')
    assert_raises(Fbe::Error) { a.bill }
  end

  def test_raises_on_placeholder_with_unusual_name
    ['${Fee}', '${+fee}', '${fee-1}', '${ fee }', '${}'].each do |p|
      a = Fbe::Award.new("(award (let fee 10) (aka (give fee \"bonus #{p}\") \"add #{p} points\"))")
      assert_raises(Fbe::Error, p) { a.bill }
      assert_raises(Fbe::Error, p) { a.bylaw }
    end
  end

  def test_bill_validates_zero_lines
    a = Fbe::Award.new('(award (give 0 "test ${missing}"))')
    assert_raises(Fbe::Error) { a.bill }
  end

  def test_bylaw_raises_on_undefined_var
    a = Fbe::Award.new('(award (aka (give 10 "points") "${undefined} points"))')
    assert_raises(Fbe::Error) { a.bylaw }
  end

  def test_bylaw_reports_the_real_error
    a = Fbe::Award.new('(award (aka (bogus 1) (give 5 "y") "summary"))')
    assert_includes(assert_raises(Fbe::Error) { a.bylaw }.message, "Unknown term 'bogus'")
  end

  def test_bill_reports_nil_value_apart_from_unknown_name
    a = Fbe::Award.new('(award (give (plus x 1) "test"))')
    assert_includes(assert_raises(Fbe::Error) { a.bill(x: nil) }.message, 'The value of :x is nil')
    assert_includes(assert_raises(Fbe::Error) { a.bill }.message, 'Unknown name :x')
  end

  def test_division_by_zero_raises_error
    a = Fbe::Award.new('(award (set x (div 10 0)) (give x "test"))')
    assert_raises(Fbe::Error) { a.bill }
  end

  def test_if_without_else
    [
      '(award (give (if (gt 1 2) 5) "x"))',
      '(award (give (if (lt 1 2) 5) "x"))'
    ].each do |q|
      assert_raises(Fbe::Error, q) { Fbe::Award.new(q).bill.points }
    end
  end

  def test_cannot_publish_if_with_extra_operand
    seed = Random.new_seed
    extra = Random.new(seed).rand(1..1_000)
    a = Fbe::Award.new(
      "(award (let b (if (lt 1 2) 1 2 #{extra})) (give b \"x\"))",
      judge: '', global: {}, options: nil, loog: Loog::NULL
    )
    assert_raises(Fbe::Error, "the extra operand of 'if' is not rejected, seed: #{seed}") { a.bylaw }
  end

  def test_cannot_publish_if_without_else
    a = Fbe::Award.new(
      '(award (let b (if (lt 1 2) 1)) (give b "x"))',
      judge: '', global: {}, options: nil, loog: Loog::NULL
    )
    assert_raises(Fbe::Error, "the 'if' without an else branch is not rejected") { a.bylaw }
  end

  def test_cannot_publish_if_with_only_condition
    a = Fbe::Award.new('(award (give (if (lt 1 2)) "x"))', judge: '', global: {}, options: nil, loog: Loog::NULL)
    assert_raises(Fbe::Error, "the 'if' with a condition alone is not rejected") { a.bylaw }
  end

  def test_cannot_publish_if_with_extra_operand_in_set
    a = Fbe::Award.new(
      '(award (set b (if (lt 1 2) 1 2 99)) (give b "x"))',
      judge: '', global: {}, options: nil, loog: Loog::NULL
    )
    assert_raises(Fbe::Error, "the extra operand of 'if' in 'set' is not rejected") { a.bylaw }
  end

  def test_cannot_publish_nested_if_with_extra_operand
    a = Fbe::Award.new(
      '(award (let b (if (lt 1 2) (if (gt 3 4) 5 6 7) 2)) (give b "x"))',
      judge: '', global: {}, options: nil, loog: Loog::NULL
    )
    assert_raises(Fbe::Error, "the extra operand of a nested 'if' is not rejected") { a.bylaw }
  end

  def test_publishes_if_with_three_operands
    md = Fbe::Award.new(
      '(award (let b (if (lt 1 2) 1 2)) (give b "x"))',
      judge: '', global: {}, options: nil, loog: Loog::NULL
    ).bylaw.markdown
    assert_includes(md, 'if **1** < **2** then **1** else **2**', md)
  end

  def test_rounds_float_variable_in_award_text
    g = Fbe::Award.new('(award (set d (div 47.9 24)) (give 8 "a") (give -2 "for ${d} days"))').bill.greeting
    assert_includes(g, '-2 for 2 days', g)
  end

  def test_div_does_not_truncate_integers
    assert_equal(3, Fbe::Award.new('(award (give (times (div 3 2) 2) "x"))').bill.points)
  end

  def test_prints_a_whole_number_without_a_decimal_part
    bylaw = Fbe::Award::Bylaw.new
    bylaw.let(:fee, 1.0)
    bylaw.let(:rate, 0.5)
    bylaw.line('deduct ${fee} points at ${rate} each')
    assert_includes(bylaw.markdown, 'deduct **1** points at **0.5** each')
  end
end
