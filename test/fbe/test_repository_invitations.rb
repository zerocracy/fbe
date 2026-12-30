# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/fbe/octo'
require_relative '../test__helper'

class TestRepositoryInvitations < Fbe::Test
  def test_removes_the_accepted_invitation
    client = Fbe::FakeOctokit.new
    original = client.user_repository_invitations
    assert_equal([1, 2], original.map(&:id))
    original.first.repository.name = 'edited locally'
    refute_equal('edited locally', client.user_repository_invitations.first.repository.name)
    assert(client.accept_repository_invitation(original.first.id))
    assert_equal([2], client.user_repository_invitations.map(&:id))
    assert_raises(Octokit::NotFound) { client.accept_repository_invitation(1) }
    assert_raises(Octokit::NotFound) { client.accept_repository_invitation(999) }
    assert(client.accept_repository_invitation('2'))
    assert_empty(client.user_repository_invitations)
    assert_equal([1, 2], Fbe::FakeOctokit.new.user_repository_invitations.map(&:id))
  end

  def test_accepts_each_invitation_once
    client = Fbe::FakeOctokit.new
    outcomes =
      Array.new(2) do
        Thread.new do
          client.accept_repository_invitation(1)
        rescue Octokit::NotFound
          false
        end
      end
    assert_equal(1, outcomes.count(&:value))
    assert_equal([2], client.user_repository_invitations.map(&:id))
  end
end
