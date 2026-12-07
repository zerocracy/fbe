# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require_relative 'test__helper'

# Verifies the package manifest when loaded by a client in another checkout.
class TestGemspec < Minitest::Test
  def test_lists_the_gem_checkout
    Dir.mktmpdir do |dir|
      assert(system('git', 'init', '--quiet', dir))
      File.write(File.join(dir, 'unrelated.txt'), 'external file')
      assert(system('git', '-C', dir, 'add', 'unrelated.txt'))
      files, status = Open3.capture2(
        { 'RUBYOPT' => nil }, RbConfig.ruby, '-rrubygems', '-e', 'puts Gem::Specification.load(ARGV.fetch(0)).files',
        File.expand_path('../fbe.gemspec', __dir__), chdir: dir
      )
      assert_predicate(status, :success?)
      assert_includes(files.lines.map(&:chomp), 'lib/fbe.rb')
      refute_includes(files.lines.map(&:chomp), 'unrelated.txt')
    end
  end
end
