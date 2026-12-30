# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'securerandom'
require_relative '../../../lib/fbe/middleware'
require_relative '../../../lib/fbe/middleware/sqlite_store'
require_relative '../../test__helper'

# Test.
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class SqliteStoreTest < Fbe::Test
  def test_keeps_a_locked_cache_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'locked.db')
      first = Fbe::Middleware::SqliteStore.new(path, '1.0')
      first.write('k', [[JSON.dump({ 'method' => 'get' }), JSON.dump({ 'status' => 200 })]])
      holder = SQLite3::Database.new(path)
      holder.execute('BEGIN EXCLUSIVE')
      second = Fbe::Middleware::SqliteStore.new(path, '1.0')
      assert_nil(second.read('k'), 'A locked cache must answer with nothing')
      holder.execute('COMMIT')
      holder.close
      refute_nil(Fbe::Middleware::SqliteStore.new(path, '1.0').read('k'), 'The entry must survive the lock')
    end
  end

  def test_simple_caching_algorithm # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('x.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0')
      k = 'some-key'
      assert_nil(store.read(k))
      assert_nil(store.delete(k))
      first = 'first value to save'
      assert_nil(store.write(k, first))
      assert_equal(first, store.read(k))
      second = 'another value to save'
      assert_nil(store.write(k, second))
      assert_equal(second, store.read(k))
      assert_nil(store.delete(k))
      assert_nil(store.read(k))
      assert_path_exists(f)
    end
  end

  def test_serializes_transactions_from_concurrent_threads
    with_tmpfile do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      state = { active: 0, overlap: false }
      guard = Mutex.new
      database = Object.new
      database.define_singleton_method(:transaction) do |&block|
        guard.synchronize do
          state[:overlap] = true if state[:active].positive?
          state[:active] += 1
        end
        sleep(0.02)
        block.call
      ensure
        guard.synchronize { state[:active] -= 1 }
      end
      store.instance_variable_set(:@db, database)
      threads =
        Array.new(2) do
          Thread.new do
            store.__send__(:perform) { sleep(0.02) }
          end
        end
      threads.each(&:value)
      refute(state[:overlap])
    end
  end

  def test_returns_empty_list
    with_tmpfile('b.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      assert_empty(store.all)
    end
  end

  def test_clear_all_keys
    with_tmpfile('a.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      k = 'a key'
      store.write(k, 'some value')
      store.clear
      assert_empty(store.all)
    end
  end

  def test_empty_all_if_not_written
    with_tmpfile do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      assert_empty(store.all)
    end
  end

  def test_wrong_db_path
    assert_raises(ArgumentError) do
      Fbe::Middleware::SqliteStore.new(nil, '0.0.0', loog: fake_loog).read('my_key')
    end
    assert_raises(ArgumentError) do
      Fbe::Middleware::SqliteStore.new('', '0.0.0', loog: fake_loog).read('my_key')
    end
    assert_raises(ArgumentError) do
      Fbe::Middleware::SqliteStore.new('/fakepath/fakefolder/test.db', '0.0.0', loog: fake_loog).read('my_key')
    end
  end

  def test_opens_a_cache_smaller_than_an_empty_database
    with_tmpfile('tiny.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, maxsize: 1).write('k', 'v')
      loog = Loog::Buffer.new
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog:, maxsize: 1).read('k')
      assert_includes(loog.to_s, 'nothing left to delete', loog.to_s)
    end
  end

  def test_not_db_file
    with_tmpfile do |f|
      File.binwrite(f, Array.new(20) { rand(0..255) }.pack('C*'))
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      assert_nil(store.read('my_key'))
    end
  end

  def test_recovers_from_a_corrupt_cache_file
    with_tmpfile do |f|
      File.binwrite(f, Array.new(20) { rand(0..255) }.pack('C*'))
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
      store.write('my_key', 'my_value')
      assert_equal('my_value', store.read('my_key'))
    end
  end

  def test_disables_itself_when_the_file_stays_unusable
    with_tmpfile do |f|
      loog = Loog::Buffer.new
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog:)
      SQLite3::Database.stub(:new, ->(*_args) { raise(SQLite3::CantOpenException, 'always broken') }) do
        assert_nil(store.read('my_key'))
        store.write('my_key', 'my_value')
        assert_nil(store.read('my_key'))
        assert_equal(1, loog.to_s.scan('disabling the cache').size)
      end
    end
  end

  def test_rejects_an_unwritable_directory
    with_tmpfile do |f|
      dir = File.dirname(f)
      File.chmod(0o500, dir)
      begin
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.0', loog: fake_loog)
        end
      ensure
        File.chmod(0o700, dir)
      end
    end
  end

  def test_close_reopens_on_next_use
    with_tmpfile('test.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.0')
      store.write('my_key', 'my_value')
      assert_equal('my_value', store.read('my_key'))
      store.close
      store.read('my_key')
      assert_equal('my_value', store.read('my_key'))
    end
  end

  def test_different_versions # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('d.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        store.write('kkk1', 'some value')
        store.write('kkk2', 'another value')
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        assert_equal('some value', store.read('kkk1'))
        assert_equal('another value', store.read('kkk2'))
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.2', loog: fake_loog).then do |store|
        assert_nil(store.read('kkk1'))
        assert_nil(store.read('kkk2'))
        store.write('fresh', 'keep')
        store.close
      end
      assert_equal('keep', Fbe::Middleware::SqliteStore.new(f, '0.0.2').read('fresh'))
    end
  end

  def test_clear_restores_the_calling_stores_version
    with_tmpfile do |f|
      current = Fbe::Middleware::SqliteStore.new(f, '2')
      current.write('fresh', 'first')
      previous = Fbe::Middleware::SqliteStore.new(f, '1')
      previous.write('old', 'prior')
      previous.close
      current.clear
      current.write('fresh', 'keep')
      current.close
      assert_equal('keep', Fbe::Middleware::SqliteStore.new(f, '2').read('fresh'))
    end
  end

  def test_default_value_limit_accepts_exactly_ten_kilobytes_of_json
    with_tmpfile do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '1')
      value = 'x' * (Integer(Filesize.from('10Kb')) - JSON.dump('').bytesize)
      store.write('k', value)
      assert_equal(value, store.read('k'))
      store.write('k', "#{value}x")
      assert_nil(store.read('k'))
    end
  end

  def test_deletes_an_entry_when_json_parse_raises_a_type_error
    with_tmpfile do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '1')
      store.write('broken', 'value')
      JSON.stub(:parse, ->(_value) { raise(TypeError) }) do
        assert_nil(store.read('broken'))
      end
      assert_empty(store.all)
    end
  end

  def test_initialize_wrong_version
    with_tmpfile('e.db') do |f|
      msg = 'Version cannot be nil or empty'
      assert_raises(ArgumentError) { Fbe::Middleware::SqliteStore.new(f, nil, loog: fake_loog) }.then do |ex|
        assert_match(msg, ex.message)
      end
      assert_raises(ArgumentError) { Fbe::Middleware::SqliteStore.new(f, '', loog: fake_loog) }.then do |ex|
        assert_match(msg, ex.message)
      end
    end
  end

  def test_skip_write_if_value_too_large # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('a.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        store.write('a', 'a' * 9_997)
        store.write('b', 'b' * 9_998)
        store.write('c', SecureRandom.alphanumeric(Integer(Float(19_999 * 1.4).round)))
        store.write('d', SecureRandom.alphanumeric(Integer(Float(30_000 * 1.4).round)))
        assert_equal('a' * 9_997, store.read('a'))
        assert_equal('b' * 9_998, store.read('b'))
        assert_nil(store.read('c'))
        assert_nil(store.read('d'))
      end
    end
  end

  def test_shrink_cache_if_too_large # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('large.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        store.write('a', 'aa')
        Time.stub(:now, (Time.now - (5 * 60 * 60)).round) do
          store.write('b', 'bb')
          store.write('c', 'cc')
        end
        assert_equal('cc', store.read('c'))
        Time.stub(:now, rand((Time.now - (5 * 60 * 60))..Time.now).round) do
          key = 'a' * 65_536
          value = SecureRandom.alphanumeric(8_192)
          52.times do
            store.write(key, value)
            key = key.next
          end
        end
      end
      assert_operator(File.size(f), :>, 10 * 1024 * 1024)
      loog = Loog::Buffer.new
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog:).then do |store|
        assert_equal('aa', store.read('a'))
        assert_nil(store.read('b'))
        assert_equal('cc', store.read('c'))
        assert_operator(File.size(f), :<=, 10 * 1024 * 1024)
        assert_match(/Deleted [1-9]\d* old cache entries/, loog.to_s)
      end
    end
  end

  def test_upgrade_sqlite_schema_for_add_touched_at_column
    with_tmpfile('a.db') do |f|
      SQLite3::Database.new(f).tap do |d|
        d.execute('CREATE TABLE IF NOT EXISTS cache(key TEXT UNIQUE NOT NULL, value TEXT);')
        [
          ['key1', Zlib::Deflate.deflate(JSON.dump('value1'))],
          ['key2', Zlib::Deflate.deflate(JSON.dump('value2'))]
        ].each { d.execute('INSERT INTO cache(key, value) VALUES(?1, ?2);', _1) }
        d.execute('CREATE TABLE IF NOT EXISTS meta(key TEXT UNIQUE NOT NULL, value TEXT);')
        d.execute("INSERT INTO meta(key, value) VALUES('version', ?);", ['0.0.1'])
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        assert_equal('value1', store.read('key1'))
        assert_equal('value2', store.read('key2'))
      rescue SQLite3::SQLException => e
        assert_nil(e)
      end
    end
  end

  def test_use_compress_for_stored_data
    with_tmpfile('c.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, maxvsize: '1Mb').then do |store|
        a = SecureRandom.alphanumeric(200)
        store.write('a', a)
        store.write('b', 'b' * 100_000)
        assert_equal(a, store.read('a'))
        assert_equal('b' * 100_000, store.read('b'))
        store.all.each do |k, v|
          case k
          when 'a'
            assert_operator(v.size, :<, a.size)
          when 'b'
            assert_operator(v.size, :<, 100_000)
          end
        end
      end
    end
  end

  def test_bad_read_preserves_a_replacement_written_during_decoding
    with_tmpfile('shared.db') do |path|
      reader = Fbe::Middleware::SqliteStore.new(path, '1.0')
      writer = Fbe::Middleware::SqliteStore.new(path, '1.0')
      reader.write('k', 'old')
      SQLite3::Database.open(path) { |db| db.execute("UPDATE cache SET value = 'invalid' WHERE key = 'k'") }
      inflate = Zlib::Inflate.method(:inflate)
      replacement =
        lambda do |bytes|
          writer.write('k', 'fresh')
          inflate.call(bytes)
        end
      Zlib::Inflate.stub(:inflate, replacement) { assert_nil(reader.read('k')) }
      assert_equal('fresh', reader.read('k'))
    ensure
      reader&.close
      writer&.close
    end
  end

  def test_corrupted_compression_stored_data
    with_tmpfile('c.db') do |f|
      SQLite3::Database.new(f).tap do |d|
        d.execute('CREATE TABLE IF NOT EXISTS cache(key TEXT UNIQUE NOT NULL, value TEXT);')
        [
          ['my_key', JSON.dump('value1')]
        ].each { d.execute('INSERT INTO cache(key, value) VALUES(?1, ?2);', _1) }
        d.execute('CREATE TABLE IF NOT EXISTS meta(key TEXT UNIQUE NOT NULL, value TEXT);')
        d.execute("INSERT INTO meta(key, value) VALUES('version', ?);", ['0.0.1'])
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        assert_nil(store.read('my_key'))
        assert_predicate(store.all.count, :zero?)
      end
    end
  end

  def test_non_json_deflated_payload_does_not_raise
    with_tmpfile('c.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        store.__send__(:perform) do |t|
          t.execute(
            'INSERT INTO cache(key, value, touched_at, created_at) VALUES(?1, ?2, ?3, ?3);',
            ['poisoned', Zlib::Deflate.deflate('not a json document'), Time.now.utc.iso8601]
          )
        end
        assert_nil(store.read('poisoned'))
        assert_predicate(store.all.count, :zero?)
      end
    end
  end

  def test_upgrade_sqlite_schema_for_add_created_at_column
    with_tmpfile('a.db') do |f|
      SQLite3::Database.new(f).tap do |d|
        d.execute('CREATE TABLE IF NOT EXISTS cache(key TEXT UNIQUE NOT NULL, value TEXT, touched_at TEXT NOT NULL);')
        [
          ['key1', Zlib::Deflate.deflate(JSON.dump('value1')), Time.now.utc.iso8601],
          ['key2', Zlib::Deflate.deflate(JSON.dump('value2')), Time.now.utc.iso8601]
        ].each { d.execute('INSERT INTO cache(key, value, touched_at) VALUES(?1, ?2, ?3);', _1) }
        d.execute('CREATE TABLE IF NOT EXISTS meta(key TEXT UNIQUE NOT NULL, value TEXT);')
        d.execute("INSERT INTO meta(key, value) VALUES('version', ?);", ['0.0.1'])
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        assert_equal('value1', store.read('key1'))
        assert_equal('value2', store.read('key2'))
      rescue SQLite3::SQLException => e
        assert_nil(e)
      end
    end
  end

  def test_set_correct_ttl
    with_tmpfile('c.db') do |f|
      s = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: nil)
      refute_nil(s)
      s = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24)
      refute_nil(s)
    end
  end

  def test_set_incorrect_ttl # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('c.db') do |f|
      ex =
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 0)
        end
      assert_equal('TTL can be nil or Integer > 0', ex.message)
      ex =
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: -10)
        end
      assert_equal('TTL can be nil or Integer > 0', ex.message)
      ex =
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 10.0)
        end
      assert_equal('TTL can be nil or Integer > 0', ex.message)
      ex =
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: '10')
        end
      assert_equal('TTL can be nil or Integer > 0', ex.message)
      ex =
        assert_raises(ArgumentError) do
          Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: Object.new)
        end
      assert_equal('TTL can be nil or Integer > 0', ex.message)
    end
  end

  def test_delete_keys_if_ttl_expired # rubocop:disable Minitest/MultipleAssertions
    with_tmpfile('c.db') do |f|
      now = Time.now
      Time.stub(:now, now) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).then do |s|
          s.write('test1', 'value1')
          s.write('test2', 'value2')
        end
      end
      Time.stub(:now, now + (12 * 60 * 60)) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).then do |s|
          s.write('test3', 'value3')
          s.write('test4', 'value4')
        end
      end
      Time.stub(:now, now + (24 * 60 * 60)) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).then do |s|
          assert_equal('value1', s.read('test1'))
          assert_equal('value2', s.read('test2'))
          assert_equal('value3', s.read('test3'))
          assert_equal('value4', s.read('test4'))
        end
      end
      Time.stub(:now, now + (24 * 60 * 60) + 1) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).then do |s|
          assert_nil(s.read('test1'))
          assert_nil(s.read('test2'))
          assert_equal('value3', s.read('test3'))
          assert_equal('value4', s.read('test4'))
        end
      end
    end
  end

  def test_keeps_a_key_written_again_before_its_ttl_expired
    with_tmpfile('c.db') do |f|
      now = Time.now
      Time.stub(:now, now) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).write('test1', 'value1')
      end
      Time.stub(:now, now + (20 * 60 * 60)) do
        Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).write('test1', 'value2')
      end
      Time.stub(:now, now + (30 * 60 * 60)) do
        assert_equal(
          'value2', Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, ttl: 24).read('test1'),
          'a key written again is dropped by the age of its first write'
        )
      end
    end
  end

  def test_set_correct_cache_min_age
    with_tmpfile('c.db') do |f|
      s = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: nil)
      refute_nil(s)
      s = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 600)
      refute_nil(s)
    end
  end

  def test_set_incorrect_cache_min_age
    with_tmpfile('c.db') do |f|
      msg = 'Cache min age can be nil or Integer > 0'
      [0, -50, 120.0, '120', Object.new].each do |cache_min_age|
        ex =
          assert_raises(ArgumentError) do
            Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age:)
          end
        assert_equal(msg, ex.message)
      end
    end
  end

  def test_not_overwrite_cache_control # rubocop:disable Metrics/AbcSize, Minitest/MultipleAssertions
    with_tmpfile('t.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 30).then do |store|
        store.write(
          'test1',
          faraday_value(resp: { 'response_headers' => { 'cache-control' => 'public, max-age=60, s-maxage=60' } })
        )
        store.write(
          'test2',
          faraday_value(resp: { 'response_headers' => { 'cache-control' => 'public, max-age=30, s-maxage=30' } })
        )
        store.write(
          'test3',
          faraday_value(resp: { 'response_headers' => { 'content-type' => 'application/json; charset=utf-8' } })
        )
        store.write('test4', faraday_value(resp: { 'status' => 200, 'body' => '{"some":"value"}' }))
        store.write('test5', faraday_value(resp: {}))
        store.write('test6', [[JSON.dump({ 'method' => 'get' }), 1]])
        store.write('test7', faraday_value(resp: 'some string'))
        store.write('test8', faraday_value(resp: nil))
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        assert_equal(
          'public, max-age=60, s-maxage=60',
          JSON.parse(store.read('test1')[0][1]).dig('response_headers', 'cache-control')
        )
        assert_equal(
          'public, max-age=30, s-maxage=30',
          JSON.parse(store.read('test2')[0][1]).dig('response_headers', 'cache-control')
        )
        assert_equal('max-age=30', JSON.parse(store.read('test3')[0][1]).dig('response_headers', 'cache-control'))
        assert_nil(JSON.parse(store.read('test4')[0][1]).dig('response_headers', 'cache-control'))
        assert_nil(JSON.parse(store.read('test5')[0][1]).dig('response_headers', 'cache-control'))
        assert_equal(1, store.read('test6')[0][1])
        assert_equal(JSON.dump('some string'), store.read('test7')[0][1])
        assert_nil(store.read('test8')[0][1])
      end
    end
  end

  def test_does_not_mutate_original_value
    with_tmpfile('x.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 300)
      original = faraday_value(resp: { 'response_headers' => { 'cache-control' => 'public, max-age=60' } })
      prior = original[0][1].dup
      store.write('test', original)
      assert_equal(prior, original[0][1], 'original value must not be mutated')
    end
  end

  def test_overwrite_cache_control
    with_tmpfile('t.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 300).then do |store|
        store.write(
          'test1',
          faraday_value(resp: { 'response_headers' => { 'cache-control' => 'public, max-age=60, s-maxage=60' } })
        )
      end
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 1555).then do |store|
        store.write(
          'test2',
          faraday_value(resp: { 'response_headers' => { 'cache-control' => 'public, max-age=60, s-maxage=60' } })
        )
      end
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog)
      assert_equal(
        'public, max-age=300, s-maxage=300',
        JSON.parse(store.read('test1')[0][1]).dig('response_headers', 'cache-control')
      )
      assert_equal(
        'public, max-age=1555, s-maxage=1555',
        JSON.parse(store.read('test2')[0][1]).dig('response_headers', 'cache-control')
      )
    end
  end

  def test_quoted_cache_age_obeys_the_configured_minimum
    with_tmpfile('quoted.db') do |file|
      store = Fbe::Middleware::SqliteStore.new(file, '0.0.1', loog: fake_loog, cache_min_age: 300)
      control = 'public, max-age="3", S-MAXAGE="450", example="12"'
      store.write('quoted', faraday_value(resp: { 'response_headers' => { 'cache-control' => control } }))
      saved = JSON.parse(store.read('quoted')[0][1]).dig('response_headers', 'cache-control')
      assert_equal('public, max-age=300, S-MAXAGE=450, example="12"', saved)
      store.close
    end
  end

  def test_quoted_cache_age_preserves_extensions_before_either_age_directive
    with_tmpfile('extensions.db') do |file|
      store = Fbe::Middleware::SqliteStore.new(file, '0.0.1', loog: fake_loog, cache_min_age: 300)
      extensions = 'x-max-age=17, x-s-maxage=19, example="left, max-age=11, right"'
      control = "#{extensions}, max-age=\"3\", s-maxage=\"4\""
      store.write('quoted', faraday_value(resp: { 'response_headers' => { 'cache-control' => control } }))
      saved = JSON.parse(store.read('quoted')[0][1]).dig('response_headers', 'cache-control')
      assert_equal("#{extensions}, max-age=300, s-maxage=300", saved)
      store.close
    end
  end

  def test_sets_cache_min_age_when_response_names_none
    with_tmpfile('none.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 300)
      store.write('absent', faraday_value(resp: { 'response_headers' => {} }))
      store.write('nocache', faraday_value(resp: { 'response_headers' => { 'cache-control' => 'private, no-cache' } }))
      assert_equal('max-age=300', JSON.parse(store.read('absent')[0][1]).dig('response_headers', 'cache-control'))
      assert_equal(
        'private, max-age=300',
        JSON.parse(store.read('nocache')[0][1]).dig('response_headers', 'cache-control')
      )
      store.close
    end
  end

  def test_overwrite_cache_control_ignoring_directive_case
    %w[max-age Max-Age MAX-AGE s-maxage S-MAXAGE].each do |directive|
      with_tmpfile('case.db') do |f|
        store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 300)
        store.write(
          'test',
          faraday_value(resp: { 'response_headers' => { 'cache-control' => "public, #{directive}=0" } })
        )
        assert_equal(
          "public, #{directive}=300",
          JSON.parse(store.read('test')[0][1]).dig('response_headers', 'cache-control')
        )
        store.close
      end
    end
  end

  def test_skip_write_of_a_broken_request
    with_tmpfile('broken.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog).then do |store|
        store.write('a', [['this is not json', '{}']])
        assert_nil(store.read('a'))
      end
    end
  end

  def test_overwrite_cache_control_ignoring_header_case
    %w[cache-control Cache-Control CACHE-CONTROL].each do |header|
      with_tmpfile('header.db') do |f|
        store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, cache_min_age: 300)
        store.write('test', faraday_value(resp: { 'response_headers' => { header => 'private, max-age=60' } }))
        assert_equal({ header => 'private, max-age=300' }, JSON.parse(store.read('test')[0][1])['response_headers'])
        store.close
      end
    end
  end

  def test_drops_previous_value_when_refusing_to_write
    with_tmpfile('refuse.db') do |f|
      Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog, maxvsize: '1Kb').then do |store|
        [
          'b' * 5000,
          [['this is not json', '{}']],
          faraday_value(req: { 'method' => 'post', 'url' => 'https://example.com/test' })
        ].each do |refused|
          store.write('k', 'a' * 100)
          store.write('k', refused)
          assert_nil(store.read('k'))
        end
      end
    end
  end

  def test_dont_save_authorization_token
    seed = Random.new_seed
    token = "ghp_#{Random.new(seed).bytes(18).unpack1('H*')}"
    req = { 'method' => 'get', 'url' => 'https://api.github.com/user', 'headers' => { 'Authorization' => "token #{token}" } }
    with_tmpfile('token.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog)
      store.write('k', faraday_value(req:))
      refute_includes(Zlib::Inflate.inflate(store.all.first[1]), token, "token is saved in clear form (seed: #{seed})")
    end
  end

  def test_dont_save_authorization_token_in_any_header_case
    seed = Random.new_seed
    token = "ghp_#{Random.new(seed).bytes(18).unpack1('H*')}"
    with_tmpfile('lower.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog)
      %w[authorization AUTHORIZATION].each_with_index do |header, i|
        req = { 'method' => 'get', 'url' => 'https://ж.com', 'headers' => { header => "Bearer #{token}" } }
        store.write("k#{i}", faraday_value(req:))
      end
      saved = store.all.map { |r| Zlib::Inflate.inflate(r[1]) }.join
      refute_includes(saved, token, "token is saved under some header case (seed: #{seed})")
    end
  end

  def test_drops_authorization_from_saved_vary
    resp = { 'response_headers' => { 'vary' => 'Accept, Authorization, Cookie, X-GitHub-OTP' } }
    with_tmpfile('vary.db') do |f|
      store = Fbe::Middleware::SqliteStore.new(f, '0.0.1', loog: fake_loog)
      store.write('v', faraday_value(resp:))
      assert_equal(
        'Accept, Cookie, X-GitHub-OTP', JSON.parse(store.read('v')[0][1]).dig('response_headers', 'vary'),
        'saved response still varies on the token that is no longer saved'
      )
    end
  end

  private

  def with_tmpfile(name = 'test.db', &)
    Dir.mktmpdir do |dir|
      yield(File.expand_path(name, dir))
    end
  end

  def faraday_value(
    req: {
      'method' => 'get',
      'url' => 'https://example.com/test',
      'headers' => { 'Content-Type' => 'application/json' }
    },
    resp: {
      'status' => 200,
      'body' => '{"some":"value"}',
      'response_headers' => { 'content-type' => 'application/json; charset=utf-8' }
    }
  )
    value = []
    value << JSON.dump(req) if req
    value << JSON.dump(resp) if resp
    [value]
  end
end
