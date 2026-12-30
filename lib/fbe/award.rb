# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/syntax'
require 'joined'
require_relative 'fb'

# A generator of awards.
#
# First, you should create a bylaw, using the same Lisp-ish syntax as
# we use in queries to a Factbase, for example:
#
#  require 'fbe/award'
#  a = Fbe::Award.new('(award (in loc "lines") (give (times loc 5) "for LoC"))')
#
# Then, you can either get a bill from it:
#
#  b = a.bill(loc: 345)
#  puts b.points  # how many points to reward, a number
#  puts b.greeting  # how to explain the reward, a text
#
# Or else, you can get a bylaw text:
#
#  p = a.bylaw
#  puts p.markdown  # Markdown of the bylaw
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024 Yegor Bugayenko
# License:: MIT
class Fbe::Award
  # Ctor.
  # @param [String, nil] query The query with the bylaw
  # @param [String] judge The name of the judge
  # @param [Hash] global The hash for global caching
  # @param [Judges::Options] options The options coming from the +judges+ tool
  # @param [Loog] loog The logging facility
  def initialize(query = nil, judge: $judge, global: $global, options: $options, loog: $loog)
    query = Fbe.pmp(fb: Fbe.fb, global:, options:, loog:).hr.public_send(judge.tr('-', '_')) if query.nil?
    @query = query
  end

  # Build a bill object from this award query.
  # @param [Hash] vars Hash of variables
  # @return [Fbe::Award::Bill] The bill
  def bill(vars = {})
    term = Factbase::Syntax.new(@query).to_term
    term.redress!(Fbe::Award::BTerm)
    bill = Bill.new
    vars.each { |k, v| bill.set(k, v) }
    term.bill_to(bill)
    bill
  end

  # Build a bylaw object from this award query.
  # @return [Fbe::Award::Bylaw] The bylaw
  def bylaw
    term = Factbase::Syntax.new(@query).to_term
    term.redress!(Fbe::Award::BTerm)
    term.redress!(Fbe::Award::PTerm)
    bylaw = Bylaw.new
    term.publish_to(bylaw)
    bylaw
  end

  # A term module for processing award billing logic.
  #
  # This module is used to extend Factbase terms to handle award calculations
  # and billing operations. It provides methods to calculate point values and
  # evaluate complex award expressions.
  module BTerm
    # Returns a string representation of the term.
    #
    # @return [String] The term as a string in S-expression format
    # @example
    #   term.to_s #=> '(give (times loc 5) "for LoC")'
    def to_s
      "(#{@op} #{@operands.map { |o| o.is_a?(String) ? o.inspect : o.to_s }.join(' ')})"
    end

    # Indicates whether the term is static.
    #
    # @return [Boolean] Always returns true for BTerm
    def static?
      true
    end

    # Indicates whether the term is abstract.
    #
    # @return [Boolean] Always returns false for BTerm
    def abstract?
      false
    end

    # Processes this term and applies its operations to a bill.
    #
    # @param [Fbe::Award::Bill] bill The bill to update
    # @return [nil]
    # @raise [Fbe::Error] If there's a failure processing any term
    # @example
    #   term = Factbase::Syntax.new('(award (give 100 "for effort"))').to_term
    #   term.redress!(Fbe::Award::BTerm)
    #   bill = Fbe::Award::Bill.new
    #   term.bill_to(bill)
    #   bill.points #=> 100
    def bill_to(bill)
      case @op
      when :award
        @operands.each do |o|
          o.bill_to(bill)
        rescue StandardError => e
          raise(Fbe::Error, "Failure in #{o}: #{e.message}")
        end
      when :aka
        @operands[0..-2].each do |o|
          o.bill_to(bill)
        rescue StandardError => e
          raise(Fbe::Error, "Failure in #{o}: #{e.message}")
        end
      when :let, :set
        v = to_val(@operands[1], bill)
        raise(Fbe::Error, "Can't #{@op.inspect} #{@operands[0].inspect} to nil") if v.nil?
        bill.set(@operands[0], v)
      when :give
        text = @operands[1]
        text = '' if text.nil?
        bill.line(to_val(@operands[0], bill), text)
      when :explain, :in
        nil
      else
        raise(Fbe::Error, "Unknown term '#{@op}'")
      end
    end

    # Evaluates a value in the context of a bill.
    #
    # @param [Object] any The value to evaluate (symbol, term, or literal)
    # @param [Fbe::Award::Bill] bill The bill providing context for evaluation
    # @return [Object] The evaluated value
    # @raise [Fbe::Error] If a symbol isn't found in the bill
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.set(:loc, 100)
    #   term.to_val(:loc, bill) #=> 100
    def to_val(any, bill)
      if any.is_a?(BTerm)
        any.calc(bill)
      elsif any.is_a?(Symbol)
        unless bill.vars.key?(any)
          raise(Fbe::Error, "Unknown name #{any.inspect} among: #{bill.vars.keys.map(&:inspect).joined}")
        end
        v = bill.vars[any]
        raise(Fbe::Error, "The value of #{any.inspect} is nil") if v.nil?
        v
      else
        any
      end
    end

    # Calculates the value of this term in the context of a bill.
    #
    # This method evaluates terms like arithmetic operations, logical
    # operations, and other expressions based on the operator type.
    #
    # @param [Fbe::Award::Bill] bill The bill providing context for calculation
    # @return [Object] The calculated value (number, boolean, etc.)
    # @raise [Fbe::Error] If the term operation is unknown
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.set(:x, 10)
    #   bill.set(:y, 5)
    #   term = Factbase::Syntax.new('(times x y)').to_term
    #   term.redress!(Fbe::Award::BTerm)
    #   term.calc(bill) #=> 50
    def calc(bill) # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity
      case @op
      when :total
        bill.sum
      when :if
        raise(Fbe::Error, "The term 'if' needs three operands, #{@operands.size} given") if @operands.size < 3
        to_val(@operands[0], bill) ? to_val(@operands[1], bill) : to_val(@operands[2], bill)
      when :and
        @operands.all? { |o| to_val(o, bill) }
      when :or
        @operands.any? { |o| to_val(o, bill) }
      when :not
        !to_val(@operands[0], bill)
      when :eq
        to_val(@operands[0], bill) == to_val(@operands[1], bill)
      when :lt
        to_val(@operands[0], bill) < to_val(@operands[1], bill)
      when :lte
        to_val(@operands[0], bill) <= to_val(@operands[1], bill)
      when :gt
        to_val(@operands[0], bill) > to_val(@operands[1], bill)
      when :gte
        to_val(@operands[0], bill) >= to_val(@operands[1], bill)
      when :div
        divisor = to_val(@operands[1], bill)
        raise(Fbe::Error, 'Division by zero in award calculation') if divisor.zero?
        to_val(@operands[0], bill).fdiv(divisor)
      when :times
        to_val(@operands[0], bill) * to_val(@operands[1], bill)
      when :plus
        to_val(@operands[0], bill) + to_val(@operands[1], bill)
      when :minus
        to_val(@operands[0], bill) - to_val(@operands[1], bill)
      when :max
        [to_val(@operands[0], bill), to_val(@operands[1], bill)].max
      when :min
        [to_val(@operands[0], bill), to_val(@operands[1], bill)].min
      when :between
        v = to_val(@operands[0], bill)
        a = to_val(@operands[1], bill)
        b = to_val(@operands[2], bill)
        min, max = [a.abs, b.abs].minmax
        return 0 if v.abs < min
        (v.negative? ? -1 : 1) * v.abs.clamp(min, max)
      else
        raise(Fbe::Error, "Unknown term '#{@op}'")
      end
    end
  end

  # A term for bylaw.
  module PTerm
    def to_s # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity
      case @op
      when :total
        'total'
      when :if
        "if #{to_p(@operands[0])} then #{to_p(@operands[1])} else #{to_p(@operands[2])}"
      when :and
        @operands.map { |o| to_p(o) }.join(' and ')
      when :or
        @operands.map { |o| to_p(o) }.join(' or ')
      when :not
        "not #{to_p(@operands[0])}"
      when :eq
        "#{to_p(@operands[0])} = #{to_p(@operands[1])}"
      when :lt
        "#{to_p(@operands[0])} < #{to_p(@operands[1])}"
      when :lte
        "#{to_p(@operands[0])} ≤ #{to_p(@operands[1])}"
      when :gt
        "#{to_p(@operands[0])} > #{to_p(@operands[1])}"
      when :gte
        "#{to_p(@operands[0])} ≥ #{to_p(@operands[1])}"
      when :div
        "#{grouped(0)} ÷ #{grouped(1)}"
      when :times
        "#{grouped(0)} × #{grouped(1)}"
      when :plus
        "#{grouped(0)} + #{grouped(1)}"
      when :minus
        "#{grouped(0)} - #{grouped(1)}"
      when :max
        "maximum of #{to_p(@operands[0])} and #{to_p(@operands[1])}"
      when :min
        "minimum of #{to_p(@operands[0])} and #{to_p(@operands[1])}"
      when :between
        "#{to_p(@operands[0])} clamped by absolute value between #{to_p(@operands[1])} and " \
        "#{to_p(@operands[2])}, or 0 if its absolute value is smaller than both"
      else
        "(#{@op} #{@operands.join(' ')})"
      end
    end

    def static?
      true
    end

    def abstract?
      false
    end

    def publish_to(bylaw)
      case @op
      when :award
        @operands.each do |o|
          o.publish_to(bylaw)
        rescue StandardError => e
          raise(Fbe::Error, "Failure in #{o}: #{e.message}")
        end
      when :aka
        before = bylaw.size
        saved = bylaw.intro_text
        @operands[0..-2].each do |o|
          o.publish_to(bylaw)
        rescue StandardError => e
          raise(Fbe::Error, "Failure in #{o}: #{e.message}")
        end
        bylaw.revert(bylaw.size - before)
        bylaw.intro(saved)
        bylaw.line(to_p(@operands[-1]))
      when :explain
        bylaw.intro(to_p(@operands[0]))
      when :in
        bylaw.line("assume that #{to_p(@operands[0])} is #{to_p(@operands[1])}")
      when :let
        bylaw.line("let #{to_p(@operands[0])} be equal to #{to_p(@operands[1])}")
        bylaw.let(@operands[0], to_val(@operands[1], bylaw))
      when :set
        bylaw.line("set #{to_p(@operands[0])} to #{to_p(@operands[1])}")
      when :give
        bylaw.line("award #{to_p(@operands[0])}")
      else
        raise(Fbe::Error, "Unknown term '#{@op}'")
      end
    end

    ARITHMETIC = { plus: 1, minus: 1, times: 2, div: 2 }.freeze
    private_constant :ARITHMETIC

    # Makes the text of an operand, in parentheses if its arithmetic is weaker
    # than the one of this term, or the same but not associative on the right.
    #
    # @param [Integer] pos The position of the operand
    # @return [String] The text of the operand
    def grouped(pos)
      text = to_p(@operands[pos])
      inner = @operands[pos]
      return text unless inner.is_a?(PTerm) && ARITHMETIC.key?(inner.op) && ARITHMETIC.key?(@op)
      mine = ARITHMETIC.fetch(@op)
      theirs = ARITHMETIC.fetch(inner.op)
      return text if theirs > mine
      return text if theirs == mine && (pos.zero? || %i[plus times].include?(@op))
      "(#{text})"
    end

    def to_p(any)
      case any
      when PTerm
        any.to_s
      when Symbol
        s = any.to_s
        subs = { 0 => '₀', 1 => '₁', 2 => '₂', 3 => '₃', 4 => '₄', 5 => '₅', 6 => '₆', 7 => '₇', 8 => '₈', 9 => '₉' }
        s.gsub!(/([a-z]+)([0-9])/) { |_| "#{Regexp.last_match[1]}#{subs[Integer(Regexp.last_match[2], 10)]}" }
        "_#{s.tr('_', '-')}_"
      when Integer, Float
        "**#{any}**"
      else
        any
      end
    end
  end

  # A bill class that accumulates points and explanations for rewards.
  #
  # This class tracks variables, point values, and explanatory text
  # for each award component. It provides methods to calculate total points
  # and generate a human-readable summary of the rewards.
  class Bill
    attr_reader :vars

    # Creates a new empty bill.
    #
    # @example
    #   bill = Fbe::Award::Bill.new
    def initialize
      @lines = []
      @vars = {}
    end

    # Sets a variable in the bill's context.
    #
    # @param [Symbol] var The variable name
    # @param [Object] value The value to assign
    # @return [Object] The assigned value
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.set(:lines_of_code, 500)
    def set(var, value)
      @vars[var] = value
    end

    # Adds a point value with explanatory text to the bill.
    #
    # @param [Integer, Float] value The point value to add
    # @param [String] text The explanation for these points
    # @return [nil]
    # @note Zero-valued points are ignored
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.line(50, "for code review")
    def line(value, text)
      text =
        text.gsub(/\$\{([^}]*)\}/) do |_x|
          k = Regexp.last_match[1].to_sym
          raise(Fbe::Error, "Undefined variable '#{k}' used in award text: #{text}") unless @vars.key?(k)
          @vars[k].is_a?(Float) ? whole(@vars[k]) : @vars[k]
        end
      return if value.zero?
      @lines << { v: value, t: text }
    end

    # Calculates the total points in this bill.
    #
    # @return [Integer] The sum of all point values, rounded to an integer
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.line(42.5, "for answer")
    #   bill.points #=> 43
    def points
      whole(sum)
    end

    # Calculates the exact sum of all lines, before rounding.
    #
    # @return [Integer, Float] The sum of all point values
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.line(42.5, "for answer")
    #   bill.sum #=> 42.5
    def sum
      @lines.sum { |l| l[:v] }
    end

    # Generates a human-readable summary of the bill.
    #
    # @return [String] A description of the points earned
    # @example
    #   bill = Fbe::Award::Bill.new
    #   bill.line(50, "for code review")
    #   bill.line(25, "for documentation")
    #   bill.greeting #=> "You've earned +75 points for this: +50 for code review; +25 for documentation. "
    def greeting
      items = @lines.map { |l| "#{format('%+d', whole(l[:v]))} #{l[:t]}" }
      amount = points
      unit = amount.abs == 1 ? 'point' : 'points'
      case items.size
      when 0
        "You've earned nothing. "
      when 1
        "You've earned #{format('%+d', amount)} #{unit}. "
      else
        "You've earned #{format('%+d', amount)} #{unit} for this: #{items.join('; ')}. "
      end
    end

    private

    # Rounds one line value the way the total is rounded.
    #
    # @param [Float, Integer] value The value of one line
    # @return [Integer] The value as a whole number
    def whole(value)
      Integer(Float(value).round)
    end
  end

  # A class for generating human-readable bylaws.
  #
  # This class builds textual descriptions of award bylaws including
  # introductions, calculation steps, and variable substitutions.
  # It produces Markdown-formatted output describing how awards are calculated.
  class Bylaw
    attr_reader :vars

    # Creates a new empty bylaw.
    #
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    def initialize
      @lines = []
      @intro = ''
      @vars = {}
    end

    # How many lines are in the bylaw already.
    #
    # @return [Integer] The number of lines
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.line("award 50 points")
    #   bylaw.size # => 1
    def size
      @lines.size
    end

    # Removes the specified number of most recently added lines.
    #
    # @param [Integer] num The number of lines to remove from the end
    # @return [Array] The removed lines
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.line("award 50 points")
    #   bylaw.line("award 30 points")
    #   bylaw.revert(1) # Removes "award 30 points"
    def revert(num)
      unless num.is_a?(Integer) && num >= 0
        raise(Fbe::Error, "The number of lines to revert must be a non-negative integer: #{num.inspect}")
      end
      @lines.slice!(-num, num)
    end

    # Sets the introductory text for the bylaw.
    #
    # @param [String] text The introductory text to set
    # @return [String] The introductory text
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.intro("This bylaw determines rewards for code contributions")
    def intro(text)
      @intro = text
    end

    # The introductory text set so far.
    #
    # @return [String] The introductory text
    def intro_text
      @intro
    end

    # Adds a line of text to the bylaw, replacing variable references.
    #
    # @param [String] line The line of text to add
    # @return [nil]
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.let(:points, 50)
    #   bylaw.line("award ${points} points")
    def line(line)
      line =
        line.gsub(/\$\{([^}]*)\}/) do |_x|
          k = Regexp.last_match[1].to_sym
          raise(Fbe::Error, "Undefined variable '#{k}' used in bylaw text: #{line}") unless @vars.key?(k)
          "**#{plain(@vars[k])}**"
        end
      @lines << line
    end

    # Renders a number the way a reader expects it, with no ".0" tail.
    #
    # @param [Object] value The value of a variable
    # @return [Object] The value, with a whole Float turned into an Integer
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.plain(1.0) #=> 1
    def plain(value)
      return value unless value.is_a?(Float)
      return value unless (value % 1).zero?
      Integer(value)
    end

    # Registers a variable with its value for substitution in lines.
    #
    # @param [Symbol] key The variable name
    # @param [Object] value The value to associate with the variable
    # @return [Object] The assigned value
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.let(:points, 50)
    def let(key, value)
      @vars[key] = value
    end

    # Generates a Markdown-formatted representation of the bylaw.
    #
    # @return [String] The bylaw formatted as Markdown text
    # @example
    #   bylaw = Fbe::Award::Bylaw.new
    #   bylaw.intro("This bylaw rewards code contributions")
    #   bylaw.line("award **50** points")
    #   bylaw.markdown
    #   #=> "This bylaw rewards code contributions. Here is how it's calculated: Just award **50** points."
    def markdown
      pars = []
      pars << "#{@intro}." unless @intro.strip.empty?
      pars << 'Here is how it\'s calculated:'
      if @lines.size == 1
        pars << "Just #{@lines.first}."
      else
        pars += @lines.each_with_index.map { |t, i| "#{i.zero? ? 'First' : 'Then'}, #{t}." }
      end
      pars.join(' ')
        .gsub(/(\bset (_[^_\s]+_) to (?:(?!\. ).)*)\. Then, award \2\./, '\1, and award \2.')
        .gsub(/\s{2,}/, ' ')
    end
  end
end
