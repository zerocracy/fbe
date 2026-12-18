# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../fbe'
require_relative 'fb'

# Overwrites properties, adding absent ones in place and recreating the fact when needed.
#
# If the property doesn't exist in the fact, it will be added. If it does
# exist, the entire fact will be destroyed, a new fact created with all
# existing properties, and the specified property set with the new value.
#
# Recreating the fact requires the identifier property selected by +fid+
# (by default, +_id+). Adding only absent properties happens in place and
# does not require an identifier.
#
# @param [Factbase::Fact] fact The fact to modify; an identifier is required only for recreation
# @param [String, Hash] property_or_hash The name of the property to set, or a hash of properties
# @param [Any] values The value to set (can be any type, including array) - ignored if first param is Hash
# @param [Factbase] fb The factbase to use (defaults to Fbe.fb)
# @param [String] fid The property used as the fact identifier (defaults to '_id')
# @return [nil] Nothing
# @raise [Fbe::Error] If fact is nil, recreation needs a missing identifier,
#   or property is neither a String nor a Hash
# @note This operation preserves all other properties during recreation
# @note If property already has the same single value, no changes are made
# @note Hash keys are normalized to strings; the last alias supplies the value
# @example Update a user's status
#   user = fb.query('(eq login "john")').first
#   Fbe.overwrite(user, 'status', 'active')
#   # All properties preserved, only 'status' is set to 'active'
# @example Update multiple properties at once
#   user = fb.query('(eq login "john")').first
#   Fbe.overwrite(user, { status: 'active', role: 'admin' })
#   # All properties preserved, 'status' and 'role' are updated
def Fbe.overwrite(fact, property_or_hash, values = nil, fb: Fbe.fb, fid: '_id') # rubocop:disable Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
  raise(Fbe::Error, 'The fact is nil') if fact.nil?
  raise(Fbe::Error, 'The fb is nil') if fb.nil?
  if property_or_hash.is_a?(Hash)
    changes = property_or_hash.transform_keys(&:to_s)
    before = {}
    fact.all_properties.each do |k|
      before[k.to_s] = fact[k]
    end
    modified = false
    overwrites = false
    changes.each do |k, vv|
      sk = k.to_s
      raise(Fbe::Error, "The value for #{k} is nil") if vv.nil?
      vv = [vv] unless vv.is_a?(Array)
      existing = before[sk]
      next if existing == vv
      before[sk] = vv
      modified = true
      overwrites = true unless existing.nil?
    end
    return unless modified
    unless overwrites
      append(fact, changes.reject { |key, _| fact[key] })
      return
    end
    id = fact[fid]&.first
    raise(Fbe::Error, "There is no #{fid} in the fact, cannot use Fbe.overwrite") if id.nil?
    fb.txn do |fbt|
      deleted = fbt.query("(eq #{fid} #{id})").delete!
      raise(Fbe::Error, "No facts by #{fid} = #{id}") if deleted.zero?
      raise(Fbe::Error, "#{deleted} facts share #{fid} = #{id}, cannot overwrite one of them") if deleted > 1
      n = fbt.insert
      f = n
      while f.instance_variable_defined?(:@fact) || f.instance_variable_defined?(:@origin)
        iv = f.instance_variable_defined?(:@fact) ? :@fact : :@origin
        f = f.instance_variable_get(iv)
      end
      map = f.instance_variable_get(:@map)
      %w[_id _time _version _job].each { |k| map.delete(k) if before.key?(k) }
      before.each do |k, vv|
        next unless n[k].nil?
        vv.each do |v|
          n.public_send(:"#{k}=", v)
        end
      end
    end
    return
  end
  property = property_or_hash
  raise(Fbe::Error, "The property is not a String but #{property.class} (#{property})") unless property.is_a?(String)
  raise(Fbe::Error, 'The values is nil') if values.nil?
  values = [values] unless values.is_a?(Array)
  return if !fact[property].nil? && fact[property].one? && values.one? && fact[property].first == values.first
  if fact[property].nil?
    append(fact, { property => values })
    return
  end
  before = {}
  fact.all_properties.each do |k|
    before[k.to_s] = fact[k]
  end
  id = fact[fid]&.first
  raise(Fbe::Error, "There is no #{fid} in the fact, cannot use Fbe.overwrite") if id.nil?
  fb.txn do |fbt|
    deleted = fbt.query("(eq #{fid} #{id})").delete!
    raise(Fbe::Error, "No facts by #{fid} = #{id}") if deleted.zero?
    raise(Fbe::Error, "#{deleted} facts share #{fid} = #{id}, cannot overwrite one of them") if deleted > 1
    n = fbt.insert
    f = n
    while f.instance_variable_defined?(:@fact) || f.instance_variable_defined?(:@origin)
      iv = f.instance_variable_defined?(:@fact) ? :@fact : :@origin
      f = f.instance_variable_get(iv)
    end
    map = f.instance_variable_get(:@map)
    %w[_id _time _version _job].each { |k| map.delete(k) if before.key?(k) }
    before[property.to_s] = values
    before.each do |k, vv|
      next unless n[k].nil?
      vv.each do |v|
        n.public_send(:"#{k}=", v)
      end
    end
  end
  nil
end

module Fbe
  # Check Factbase's property names and values before appending to the destination.
  def self.append(fact, additions)
    staged = Factbase.new.insert
    additions.each do |key, raw|
      values = raw.is_a?(Array) ? raw : [raw]
      values.each { |value| staged.public_send(:"#{key}=", value.instance_of?(Time) ? value.getutc : value) }
    end
    staged.all_properties.each do |key|
      next unless fact[key].nil?
      staged[key].each { |value| fact.public_send(:"#{key}=", value) }
    end
  end
  private_class_method :append
end
