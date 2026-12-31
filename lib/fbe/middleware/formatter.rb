# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'ellipsized'
require 'faraday'
require 'faraday/logging/formatter'
require_relative '../../fbe'
require_relative '../../fbe/middleware'

# Custom Faraday formatter that logs only error responses (4xx/5xx).
#
# This formatter reduces log noise by only outputting details when HTTP
# requests fail. For 403 errors with JSON responses, it shows a compact
# warning with the error message. For other errors, it logs the full
# request/response details including headers and bodies.
#
# @example Usage in Faraday middleware
#   connection = Faraday.new do |f|
#     f.response :logger, nil, formatter: Fbe::Middleware::Formatter
#   end
#
# @example Log output for 403 error
#   # GET https://api.github.com/repos/private/repo -> 403 / Repository access denied
#
# @example Log output for other errors (500, 404, etc)
#   # GET https://api.example.com/endpoint HTTP/1.1
#   #   Content-Type: "application/json"
#   #   Authorization: "Bearer [FILTERED]"
#   #
#   #   {"query": "data"}
#   # HTTP/1.1 500
#   #   Content-Type: "text/html"
#   #
#   #   Internal Server Error
#
# Author:: Yegor Bugayenko (yegor256@gmail.com)
# Copyright:: Copyright (c) 2024-2026 Zerocracy
# License:: MIT
class Fbe::Middleware::Formatter < Faraday::Logging::Formatter
  # Registers a filter that masks the credential portion of an
  # `Authorization` header so live tokens never reach the log.
  # Matches any auth scheme: `Authorization: "Bearer xxx"`,
  # `Authorization: "Basic yyy"`, etc. The scheme is preserved,
  # the credential is replaced with `[FILTERED]`.
  #
  # @param [Logger] logger The Faraday-supplied logger
  # @param [Hash] options Faraday formatter options
  def initialize(logger:, options:)
    super
    filter(/(Authorization:[ \t]*"?(?:[^"\s]+[ \t]+)?)[^"\s]+/i, '\1[FILTERED]')
  end

  # Ignores the request, since the same environment is handed to
  # +response+ again, carrying the request fields alongside the
  # response ones. Keeping it in an instance variable would leak
  # between the requests that share one formatter.
  #
  # @param [Hash] _http Request data including method, url, headers, and body
  # @return [void]
  def request(_http)
    nil
  end

  # Logs HTTP response details only for error responses (4xx/5xx).
  #
  # @param [Hash] http Response data including status, headers, and body
  # @return [void]
  # @note Only logs when status >= 400
  # @note Special handling for 403 JSON responses to show compact error message
  def response(http) # rubocop:disable Metrics/AbcSize
    return if http.status < 400
    http = http.dup
    http.request_body = encoded(http.request_body)
    http.response_body = encoded(http.response_body)
    type = http.response_headers&.[]('content-type').to_s.partition(';').first.strip.downcase
    if http.status == 403 && type.match?(%r{\A(?:application/json|[^/]+/[^/]+\+json)\z})
      msg =
        begin
          body = http.response_body
          parsed = body.is_a?(Hash) ? body : JSON.parse(body)
          parsed.fetch('message') { parsed[:message] } if parsed.is_a?(Hash)
        rescue JSON::ParserError, TypeError
          nil
        end
      unless msg.nil?
        msg = apply_filters(msg.to_s)
        warn(["#{http.method.upcase} #{apply_filters(http.url.to_s)}", '->', http.status, '/', msg].join(' '))
        return
      end
    end
    if http.status >= 500 && type.start_with?('text')
      error(
        [
          "#{http.method.upcase} #{apply_filters(http.url.to_s)} HTTP/1.1",
          shifted(apply_filters(dump_headers(http.request_headers))),
          '',
          shifted(apply_filters(http.request_body)),
          "HTTP/1.1 #{http.status}",
          shifted(apply_filters(dump_headers(http.response_headers))),
          '',
          shifted(apply_filters(http.response_body&.ellipsized(100, :right)))
        ].join("\n")
      )
      return
    end
    error(
      [
        "#{http.method.upcase} #{apply_filters(http.url.to_s)} HTTP/1.1",
        shifted(apply_filters(dump_headers(http.request_headers))),
        '',
        shifted(apply_filters(http.request_body)),
        "HTTP/1.1 #{http.status}",
        shifted(apply_filters(dump_headers(http.response_headers))),
        '',
        shifted(apply_filters(http.response_body))
      ].join("\n")
    )
  end

  private

  # Transcodes valid text in ASCII-incompatible encodings before filtering.
  #
  # @param [Object] body The request or response body
  # @return [Object] The UTF-8 text or the original body
  def encoded(body)
    return body unless body.is_a?(String) && body.valid_encoding? && !body.encoding.ascii_compatible?
    dump_body(body)
  end

  # Indents text with two spaces, including all lines.
  #
  # @param [String, nil] txt The text to indent
  # @return [String] The indented text, or an empty string if input was nil
  # @example
  #   shifted("line1\nline2")
  #   #=> "  line1\n  line2"
  def shifted(txt)
    return '' if txt.nil?
    "  #{txt.gsub("\n", "\n  ")}"
  end

  # Formats HTTP headers as a multi-line string.
  #
  # @param [Hash, nil] headers The headers to format
  # @return [String] The formatted headers, or an empty string if input was nil
  # @example
  #   dump_headers({"Content-Type" => "application/json", "Authorization" => "Bearer token"})
  #   #=> "Content-Type: \"application/json\"\nAuthorization: \"Bearer token\""
  def dump_headers(headers)
    return '' if headers.nil?
    headers.map { |k, v| "#{k}: #{v.inspect}" }.join("\n")
  end
end
