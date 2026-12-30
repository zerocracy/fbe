# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'delegate'
require 'nokogiri'
require 'others'
require_relative '../fbe'
require_relative 'fb'

# Takes configuration parameter from the "PMP" fact.
#
# The factbase may have a few facts with the +what+ set to +pmp+ (stands for the
# "project management plan"). These facts contain information that configures
# the project. It is expected that every fact with the +what+ set to +pmp+ also
# contains the +area+ property, which is set to one of the areas declared in
# +assets/pmp.xml+: +hr+, +integration+, +quality+, +scope+, +cost+, and
# +communications+.
#
# A property declared in +assets/pmp.xml+ is read from the pmp fact of its
# area, and falls back to its default from the XML when there is no such
# fact or the fact doesn't have the property. Only a property that is not
# declared in the XML and is absent in the factbase makes this method raise.
#
# The method uses a double nested `others` block to create a chainable interface
# that allows accessing configuration like:
#
#   Fbe.pmp.hr.days_to_reward
#   Fbe.pmp.cost.award_price
#   Fbe.pmp.quality.qos_days
#
# Custom areas (not defined in +assets/pmp.xml+) are also supported. When
# accessing a property through a custom area, the returned value is read
# directly from the factbase without XML defaults or type coercion. The
# returned +Pmpv+ object will have +nil+ for +default+, +type+, and +memo+.
# The +areas+ method lists both XML defaults and areas declared in PMP facts,
# without duplicates.
#
#   Fbe.pmp.my_custom.my_prop  # reads from factbase, no XML defaults
#
# A +bool+ property reads as a bare +true+ or +false+, so that it works
# inside +if+. Every area also answers +property+ with the full object
# for any property, a +bool+ one included:
#
#   Fbe.pmp.communications.stealth                  # false
#   Fbe.pmp.communications.property(:stealth).memo  # "Suppress all ..."
#
# @param [Factbase] fb The factbase
# @param [Hash] global The hash for global caching
# @param [Judges::Options] options Retained for compatibility with existing callers
# @param [Loog] loog Retained for compatibility with existing callers
# @return [Object] A proxy object that allows method chaining to access PMP properties
# @raise [Fbe::Error] If the factbase or any of the required globals is not set
# @example
#   # Get the minimum age of an event to reward, from the HR area
#   days = Fbe.pmp.hr.days_to_reward
#
#   # Get the price of one award point, from the cost area
#   price = Fbe.pmp.cost.award_price
#
#   # Get the window of quality-of-service metrics, from the quality area
#   window = Fbe.pmp.quality.qos_days
#
#   # Read custom property (nil default/type/memo)
#   val = Fbe.pmp.my_custom.my_prop
def Fbe.pmp(fb: Fbe.fb, global: $global, options: $options, loog: $loog) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/PerceivedComplexity
  raise(Fbe::Error, 'The fb is nil') if fb.nil?
  raise(Fbe::Error, 'The $global is not set') if global.nil?
  raise(Fbe::Error, 'The $options is not set') if options.nil?
  raise(Fbe::Error, 'The $loog is not set') if loog.nil?
  global[:mutex] ||= Mutex.new
  xml =
    global[:mutex].synchronize do
      global[:pmp_xml] ||= Nokogiri::XML(File.read(File.join(__dir__, '../../assets/pmp.xml')))
    end
  pmpv =
    Class.new(SimpleDelegator) do
      attr_reader :default, :type, :memo, :value # rubocop:disable Layout/EmptyLinesAroundAttributeAccessor
      def initialize(value, default, type, memo)
        super(value)
        @value = value
        @default = default
        @type = type
        @memo = memo
      end
    end
  whole =
    lambda do |value|
      f = Float(value)
      raise(ArgumentError, "#{value} is not a whole number") unless (f % 1).zero?
      Integer(f)
    end
  query = ->(area) { fb.query("(and (eq what 'pmp') (eq area '#{area}'))") }
  owner = ->(area, param) { query.call(area).each.find { |f| !f[param].nil? } }
  Class.new do
    define_method(:areas) do
      defaults = xml.xpath('/pmp/area/@name').map(&:value)
      declared = fb.query("(eq what 'pmp')").each.flat_map { _1[:area] || [] }
      defaults | declared
    end
    others do |*args1| # rubocop:disable Metrics/BlockLength
      area = args1.first.to_s
      node = xml.at_xpath("/pmp/area[@name='#{area}']")
      if node.nil?
        Class.new do
          define_method(:properties) do
            query.call(area).each.flat_map { |f| f.all_properties.map(&:to_s) }.tap(&:uniq!)
          end
          define_method(:property) do |name|
            public_send(name)
          end
          others do |*args2|
            param = args2.first.to_s
            result = owner.call(area, param)&.[](param)&.first
            raise(Fbe::Error, "There is no '#{param}' property in the '#{area}' area") if result.nil?
            pmpv.new(result, nil, nil, nil)
          end
        end.new
      else
        Class.new do
          define_method(:properties) do
            node.xpath('p/name').map(&:text)
          end
          others do |*args2|
            v = property(args2.first)
            v.type == 'bool' ? v.value : v
          end
          define_method(:property) do |name|
            param = name.to_s
            result = owner.call(area, param)&.[](param)&.first
            prop = node.at_xpath('p[name=$name]', nil, 'name' => param)
            default = nil
            type = nil
            memo = nil
            if prop
              default = prop.at_xpath('default').text
              type = prop.at_xpath('type').text
              memo = prop.at_xpath('memo').text
              default =
                begin
                  case type
                  when 'int' then Integer(default, 10)
                  when 'float' then Float(default)
                  when 'bool' then default == 'true'
                  else default
                  end
                rescue ArgumentError, TypeError => e
                  raise(
                    Fbe::Error,
                    "Invalid default value '#{default}' for PMP property " \
                    "'#{param}' in area '#{area}': #{e.message}"
                  )
                end
            end
            result ||= default
            raise(Fbe::Error, "There is no '#{param}' property in the '#{area}' area") if result.nil?
            result =
              begin
                case type
                when 'int' then whole.call(result)
                when 'float' then Float(result)
                when 'bool' then result.to_s == 'true'
                when 'string' then result.to_s
                else result
                end
              rescue ArgumentError, TypeError => e
                raise(
                  Fbe::Error,
                  "Invalid value '#{result}' for PMP property " \
                  "'#{param}' in area '#{area}': #{e.message}"
                )
              end
            pmpv.new(result, default, type, memo)
          end
        end.new
      end
    end
  end.new
end
