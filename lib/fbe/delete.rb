# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'
require_relative 'fb'
require_relative 'stored'

# Delete properties from a fact by creating a new fact without them.
#
# This method doesn't modify the original fact. Instead, it deletes the existing
# fact from the factbase and creates a new one with all properties except those
# specified for deletion.
#
# @param [Factbase::Fact] fact The fact to delete properties from (must have an ID)
# @param [Array<String>] props List of property names to delete
# @param [Factbase] fb The factbase to use (defaults to Fbe.fb)
# @param [String] id The property name used as unique identifier (defaults to '_id')
# @return [nil] Nothing
# @raise [Fbe::Error] If fact is nil, has no ID, or ID property doesn't exist
# @example Delete multiple properties from a fact
#   fact = fb.query('(eq type "user")').each.first
#   Fbe.delete(fact, 'age', 'city')
#   fact = fb.query("(eq _id #{fact._id})").each.first
#   # the fact has all properties now, except 'age' and 'city'
def Fbe.delete(fact, *props, fb: Fbe.fb, id: '_id') # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
  raise(Fbe::Error, 'The fact is nil') if fact.nil?
  i = fact[id]
  raise(Fbe::Error, "There is no #{id.inspect} in the fact") if i.nil?
  i = i.first
  current = stored(fact, id, fb)
  return if props.none? { |k| current[k] }
  fb.txn do |fbt|
    fact = stored(fact, id, fbt)
    next if props.all? { |k| fact[k].nil? }
    before = {}
    (fact.all_properties - props.map(&:to_s)).each do |k|
      before[k] = fact[k]
    end
    deleted = fbt.query("(eq #{id} #{i})").delete!
    raise(Fbe::Error, "#{deleted} facts share #{id} = #{i}, cannot delete one of them") if deleted > 1
    c = fbt.insert
    f = c
    while f.instance_variable_defined?(:@fact) || f.instance_variable_defined?(:@origin)
      iv = f.instance_variable_defined?(:@fact) ? :@fact : :@origin
      f = f.instance_variable_get(iv)
    end
    map = f.instance_variable_get(:@map)
    %w[_id _time _version _job].each { |k| map.delete(k) if before.key?(k) }
    before.each do |k, vv|
      next unless c[k].nil?
      vv.each do |v|
        c.public_send(:"#{k}=", v)
      end
    end
  end
  nil
end
