# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../../lib/fbe/octo'
require_relative '../test__helper'

class TestListingPages < Fbe::Test
  def test_pages_repository_releases
    client = Fbe::FakeOctokit.new
    repo = 'zerocracy/fbe'
    assert_equal([1, 2], client.releases(repo).map(&:id))
    assert_equal([1], client.releases(repo, page: 1, per_page: 1).map(&:id))
    assert_equal([2], client.releases(repo, 'page' => '2', 'per_page' => '1').map(&:id))
    assert_empty(client.releases(repo, page: 3, per_page: 1))
    assert_equal([1, 2], client.releases(repo, page: -1, per_page: 0).map(&:id))
  end

  def test_combines_remaining_pages_when_auto_pagination_is_active
    client = Fbe::FakeOctokit.new
    client.stub(:auto_paginate, true) do
      contributors = client.contributors('zerocracy/fbe').map(&:login)
      assert_equal(contributors.drop(2), client.contributors('zerocracy/fbe', nil, page: 2, per_page: 2).map(&:login))
      assert_equal([1, 2], client.releases('zerocracy/fbe', per_page: 1).map(&:id))
    end
  end

  def test_pages_repository_contributors
    client = Fbe::FakeOctokit.new
    repo = 'zerocracy/fbe'
    all = client.contributors(repo).map(&:login)
    pages = (1..3).map { |n| client.contributors(repo, nil, page: n, per_page: 3).map(&:login) }
    assert_equal([3, 3, 1], pages.map(&:size))
    assert_equal(all, pages.flatten)
    assert_empty(client.contributors(repo, nil, page: 4, per_page: 3))
    assert_empty(client.contributors(repo, nil, page: 10**30, per_page: 100))
  end
end
