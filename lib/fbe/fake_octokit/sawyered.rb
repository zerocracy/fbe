# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'sawyer'
require_relative 'answer'

# Turns the answers of the fake into the kind of object a real client gives.
#
# A real client answers with a +Sawyer::Resource+, which reads as +r.name+,
# as +r[:name]+ and as +r['name']+. The fake used to answer with a plain
# +Hash+, which reads only as +r[:name]+, so a judge written as +json.name+
# raised only in tests, and one written as +json['name']+ read +nil+ only in
# tests, which is worse, because nothing fails and the fact quietly gets the
# wrong value.
#
# @note Every public method of {Fbe::FakeOctokit} goes through this
class Fbe::FakeOctokit::Sawyered < Module
  # Builds a client-local agent for traversing mock resources and their links.
  #
  # @return [Sawyer::Agent] An agent that never sends real HTTP requests
  def self.offline_agent
    Sawyer::Agent.new(
      'https://api.github.com',
      links_parser: Sawyer::LinkParsers::Simple.new,
      faraday: Faraday.new { |http| http.adapter(:test) }
    )
  end

  # Builds the module and puts a wrapper around each of the given methods.
  #
  # @param [Array<Symbol>] methods The methods to wrap
  def initialize(methods)
    super()
    wrap = method(:resource)
    methods.each do |m|
      define_method(m) do |*args, **kwargs, &block|
        answer = super(*args, **kwargs, &block)
        next answer unless answer.is_a?(Hash) || answer.is_a?(Array)
        wrap.call(answer, @agent ||= Fbe::FakeOctokit::Sawyered.offline_agent)
      end
    end
  end

  # Wraps one answer, and everything inside it.
  #
  # @param [Object] obj The answer of the fake
  # @param [Sawyer::Agent] agent The agent shared by resources from this client
  # @return [Object] The same, as an answer if it was a hash
  def resource(obj, agent = Fbe::FakeOctokit::Sawyered.offline_agent)
    case obj
    when Hash
      Fbe::FakeOctokit::Answer.new(agent, obj)
    when Array
      obj.map { |o| resource(o, agent) }
    else
      obj
    end
  end
end

Fbe::FakeOctokit.__send__(:prepend, Fbe::FakeOctokit::Sawyered.new(Fbe::FakeOctokit.instance_methods(false)))
