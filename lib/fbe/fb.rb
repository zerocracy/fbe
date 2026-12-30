# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/cached/cached_factbase'
require 'factbase/impatient'
require 'factbase/indexed/indexed_factbase'
require 'factbase/logged'
require 'factbase/pre'
require 'factbase/rules'
require 'factbase/sync/sync_factbase'
require 'judges'
require 'loog'
require_relative '../fbe'

# Returns an instance of +Factbase+ (cached).
#
# Instead of using +$fb+ directly, it is recommended to use this utility
# method. It will not only return the global factbase, but will also
# make sure it's properly decorated and cached.
#
# @param [Factbase] fb The global factbase provided by the +judges+ tool
# @param [Hash] global The hash for global caching
# @param [Judges::Options] options The options coming from the +judges+ tool
# @param [Loog] loog The logging facility
# @return [Factbase] The global factbase
# @raise [ArgumentError] If the job ID is not a decimal integer
# @raise [Fbe::Error] If the +global+ already caches a factbase built from another +fb+
def Fbe.fb(fb: $fb, global: $global, options: $options, loog: $loog) # rubocop:disable Metrics/AbcSize
  raise(Fbe::Error, 'The fb is nil') if fb.nil?
  raise(Fbe::Error, 'The $global is not set') if global.nil?
  raise(Fbe::Error, 'The $options is not set') if options.nil?
  raise(Fbe::Error, 'The $loog is not set') if loog.nil?
  global[:mutex] ||= Mutex.new
  global[:mutex].synchronize do
    if global[:fb]
      unless fb.equal?(global[:fb]) || fb.equal?(global[:fb_origin])
        raise(Fbe::Error, 'The global already has a factbase built from another fb')
      end
      next global[:fb]
    end
    job = Integer(options.job_id.to_s, 10) if options.job_id
    global[:fb_origin] = fb
    global[:fb] =
      begin
        rules = Dir.glob(File.join(File.join(__dir__, '../../rules'), '*.fe')).map { |f| File.read(f) }
        fbe = Factbase::Rules.new(
          fb,
          "(and \n#{rules.join("\n")}\n)",
          uid: '_id'
        )
        fbe =
          Factbase::Pre.new(fbe) do |f, fbt|
            max = fbt.query('(max _id)').one
            f._id = (max.nil? ? 0 : max) + 1
            f._time = Time.now
            f._version = [Factbase::VERSION, Judges::VERSION, options.action_version].compact.join('/')
            f._job = job if job
          end
        Factbase::Impatient.new(
          Factbase::Logged.new(
            Factbase::SyncFactbase.new(
              Factbase::IndexedFactbase.new(
                Factbase::CachedFactbase.new(
                  fbe
                )
              )
            ),
            loog
          ),
          timeout: options.timeout || 60
        )
      end
  end
end
