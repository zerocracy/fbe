# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'judges/options'
require 'loog'
require_relative '../../lib/fbe/pmp'
require_relative '../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class TestPmp < Fbe::Test
  def test_defaults
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'hr'
    f.days_to_reward = 55
    $loog = Loog::NULL
    assert_equal(55, Fbe.pmp(loog: Loog::NULL).hr.days_to_reward)
  end

  def test_reads_property_from_second_fact_of_same_area
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    first = Fbe.fb(loog: Loog::NULL).insert
    first.what = 'pmp'
    first.area = 'hr'
    first.anger = 4
    second = Fbe.fb(loog: Loog::NULL).insert
    second.what = 'pmp'
    second.area = 'hr'
    second.days_to_reward = 55
    assert_equal(4, Fbe.pmp(loog: Loog::NULL).hr.anger)
    assert_equal(55, Fbe.pmp(loog: Loog::NULL).hr.days_to_reward)
  end

  def test_uses_explicit_factbase_after_global_cache_is_primed
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    Fbe.fb
    other = Factbase.new
    f = other.insert
    f.what = 'pmp'
    f.area = 'hr'
    f.days_to_reward = 99
    assert_equal(99, Fbe.pmp(fb: other).hr.days_to_reward)
    assert_equal(14, Fbe.pmp.hr.days_to_reward)
  end

  def test_reads_the_xml_once
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    Fbe.pmp(loog: Loog::NULL).areas
    xml = $global[:pmp_xml]
    refute_nil(xml)
    Fbe.pmp(loog: Loog::NULL).areas
    assert_same(xml, $global[:pmp_xml])
  end

  def test_some_defaults
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_equal(14, Fbe.pmp(loog: Loog::NULL).hr.days_to_reward)
    assert_equal(56, Fbe.pmp(loog: Loog::NULL).hr.days_of_running_score)
    assert_equal(10, Fbe.pmp(loog: Loog::NULL).integration.eva_interval)
    refute(Fbe.pmp(loog: Loog::NULL).communications.stealth)
  end

  def test_converts_to_correct_type
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'hr'
    f.days_to_reward = 88.0
    $loog = Loog::NULL
    assert_equal(88, Fbe.pmp(loog: Loog::NULL).hr.days_to_reward)
  end

  def test_coerces_string_property_declared_as_string
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'cost'
    f.slaves = 42
    $loog = Loog::NULL
    result = Fbe.pmp(loog: Loog::NULL).cost.slaves
    assert_kind_of(String, result.value)
    assert_equal('42', result)
  end

  def test_rejects_fractional_int
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'hr'
    f.days_to_reward = 88.5
    $loog = Loog::NULL
    assert_raises(Fbe::Error) { Fbe.pmp(loog: Loog::NULL).hr.days_to_reward }
  end

  def test_reads_meta_info
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    v = Fbe.pmp(loog: Loog::NULL).hr.days_to_reward
    assert_equal(14, v.default)
    assert_kind_of(Integer, v.default)
    assert_equal('int', v.type)
    assert_equal('Minimum age in days for an event to qualify for a reward', v.memo)
    f = Fbe.pmp(loog: Loog::NULL).cost.award_price
    assert_kind_of(Float, f.default)
    assert_equal('float', f.type)
  end

  def test_reads_memo_of_bool_property
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    refute_empty(pmp.communications.property(:stealth).memo, 'bool property has no memo')
  end

  def test_reads_type_of_bool_property
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal('bool', pmp.communications.property('stealth').type, 'bool property is not typed as bool')
  end

  def test_reads_value_of_bool_property
    seed = Random.new_seed
    flag = [true, false].sample(random: Random.new(seed))
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'communications'
    f.stealth = flag.to_s
    pmp = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal(flag, pmp.communications.property(:stealth).value, "bool property is not #{flag} (seed: #{seed})")
  end

  def test_reads_default_of_bool_property
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_same(false, pmp.communications.property(:stealth).default, 'bool property has no false default')
  end

  def test_reads_int_property_the_same_way
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal(pmp.hr.days_to_reward.value, pmp.hr.property(:days_to_reward).value, 'int property reads otherwise')
  end

  def test_reads_property_of_custom_area
    seed = Random.new_seed
    text = "ёжик-#{Random.new(seed).rand(1_000)}"
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'ünïcødé'
    f.motto = text
    pmp = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal(text, pmp.public_send(:ünïcødé).property(:motto).value, "custom property is lost (seed: #{seed})")
  end

  def test_reads_other_props
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'hr'
    f.something_else = 42
    $loog = Loog::NULL
    assert_equal(42, Fbe.pmp(loog: Loog::NULL).hr.something_else)
  end

  def test_reads_false_boolean
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'communications'
    f.stealth = 'false'
    $loog = Loog::NULL
    refute(Fbe.pmp(loog: Loog::NULL).communications.stealth)
  end

  def test_reads_true_boolean
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    f = Fbe.fb(loog: Loog::NULL).insert
    f.what = 'pmp'
    f.area = 'communications'
    f.stealth = 'true'
    $loog = Loog::NULL
    assert(Fbe.pmp(loog: Loog::NULL).communications.stealth)
  end

  def test_regression_bool_true_default
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    cust = '<pmp><area name="t"><p><name>x</name>' \
           '<default>true</default><type>bool</type><memo>x</memo></p></area></pmp>'
    orig = File.method(:read)
    File.stub(:read, ->(p, **k) { p.end_with?('pmp.xml') ? cust : orig.call(p, **k) }) do
      assert(Fbe.pmp(loog: Loog::NULL).t.x)
    end
  end

  def test_custom_area
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    fb = Fbe.fb(fb: Factbase.new, global: $global, options: $options, loog: $loog)
    f = fb.insert
    f.what = 'pmp'
    f.area = 'custom'
    f.my_prop = 42
    pmp = Fbe.pmp(fb:, loog: Loog::NULL)
    assert_equal(42, pmp.custom.my_prop)
    assert_includes(pmp.areas, 'custom')
  end

  def test_areas_merges_defaults_and_pmp_facts_without_duplicates
    fb = Factbase.new
    %w[custom custom hr].each do |area|
      f = fb.insert
      f.what = 'pmp'
      f.area = area
    end
    fb.insert.area = 'unrelated'
    fb.insert.what = 'pmp'
    areas = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL).areas
    assert_equal(1, areas.count('custom'))
    assert_equal(1, areas.count('hr'))
    refute_includes(areas, 'unrelated')
  end

  def test_custom_area_without_fact
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    fb = Factbase.new
    assert_raises(Fbe::Error) do
      Fbe.pmp(fb:, loog: Loog::NULL).custom.my_prop
    end
  end

  def test_custom_area_properties
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    $fb = Factbase.new
    f = $fb.insert
    f.what = 'pmp'
    f.area = 'custom'
    f.prop_a = 1
    f.prop_b = 2
    props = Fbe.pmp(loog: Loog::NULL).custom.properties
    assert_includes(props, 'prop_a')
    assert_includes(props, 'prop_b')
  end

  def test_cannot_read_property_with_apostrophe
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_raises(Fbe::Error, 'apostrophe in a property name is not reported as a missing property') do
      Fbe.pmp(loog: Loog::NULL).hr.public_send(:"hour'ly_rate")
    end
  end

  def test_cannot_read_property_that_injects_xpath
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_raises(Fbe::Error, 'an injected XPath predicate matches a foreign property') do
      Fbe.pmp(loog: Loog::NULL).hr.public_send(:"anger' or '1'='1")
    end
  end

  def test_cannot_read_property_with_quote
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_raises(Fbe::Error, 'double quote in a property name is not reported as a missing property') do
      Fbe.pmp(loog: Loog::NULL).hr.public_send(:'hour"ly_rate')
    end
  end

  def test_cannot_read_property_with_unicode
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_raises(Fbe::Error, 'non-ASCII property name is not reported as a missing property') do
      Fbe.pmp(loog: Loog::NULL).hr.public_send(:"дни'к_награде")
    end
  end

  def test_cannot_read_property_with_empty_name
    $fb = Factbase.new
    $global = {}
    $options = Judges::Options.new
    $loog = Loog::NULL
    assert_raises(Fbe::Error, 'empty property name is not reported as a missing property') do
      Fbe.pmp(loog: Loog::NULL).hr.public_send(:"")
    end
  end

  def test_refuses_a_missing_context
    opts = Judges::Options.new
    assert_raises(Fbe::Error) { Fbe.pmp(fb: Factbase.new, global: nil, options: opts, loog: Loog::NULL) }
    assert_raises(Fbe::Error) { Fbe.pmp(fb: Factbase.new, global: {}, options: nil, loog: Loog::NULL) }
    assert_raises(Fbe::Error) { Fbe.pmp(fb: Factbase.new, global: {}, options: opts, loog: nil) }
  end

  def test_reads_custom_area_spread_over_two_facts
    fb = Factbase.new
    { alpha: 1, beta: 2 }.each do |k, v|
      f = fb.insert
      f.what = 'pmp'
      f.area = 'custom'
      f.public_send(:"#{k}=", v)
    end
    pmp = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal(1, pmp.custom.alpha, 'the property of the first fact was not read')
    assert_equal(2, pmp.custom.beta, 'the property of the second fact was not read')
    assert_equal(%w[alpha area beta what], pmp.custom.properties.sort, 'the properties of the area were not unique')
  end

  def test_refuses_property_absent_in_every_fact_of_custom_area
    fb = Factbase.new
    2.times do |i|
      f = fb.insert
      f.what = 'pmp'
      f.area = 'custom'
      f.public_send(:"p#{i}=", i)
    end
    pmp = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    error = assert_raises(Fbe::Error) { pmp.custom.gamma }
    assert_equal("There is no 'gamma' property in the 'custom' area", error.message, 'the error is wrong')
  end

  def test_reads_custom_area_ignoring_facts_of_another_area
    fb = Factbase.new
    { 'other' => 9, 'custom' => 2 }.each do |area, v|
      f = fb.insert
      f.what = 'pmp'
      f.area = area
      f.beta = v
    end
    pmp = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_equal(2, pmp.custom.beta, 'the value came from another area')
  end

  def test_reads_the_default_award_price_as_a_float
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    value = pmp.cost.award_price.value
    assert_instance_of(Float, value)
    assert_in_delta(0.0, value)
  end

  def test_reads_a_stored_fractional_award_price
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'pmp'
    fact.area = 'cost'
    fact.award_price = '0.125'
    value = Fbe.pmp(fb:, global: {}, options: Judges::Options.new, loog: Loog::NULL).cost.award_price.value
    assert_instance_of(Float, value)
    assert_in_delta(0.125, value)
  end

  def test_lists_properties_of_an_xml_defined_area
    pmp = Fbe.pmp(fb: Factbase.new, global: {}, options: Judges::Options.new, loog: Loog::NULL)
    assert_includes(pmp.cost.properties, 'award_price')
    refute_includes(pmp.cost.properties, 'days_to_reward')
  end
end
