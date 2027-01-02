# frozen_string_literal: true

module Anfs
  # Errors to GlitchTip (Sentry's protocol) with Sentry's Ruby SDK (anfs-mszto): off unless SENTRY_DSN
  # is set (compose.yml passes ANFS_UI_SENTRY_DSN), and then nothing of Sentry is even required. On,
  # Sentry's Rack middleware gives each request its scope (the URL, the method, the headers Sentry
  # keeps without PII), and the error_handler reports what it caught (Roda answers the 500 itself, so
  # the middleware never sees the exception): grouped by GlitchTip, with its stack trace, the ui's
  # version as the release, SENTRY_ENVIRONMENT (ANFS_UI_ENVIRONMENT, local) as the environment, and
  # the request's trace id as the tag trace_id when traces are on (Tempo has the request).
  #
  # GlitchTip down costs a request nothing: an event is queued for Sentry's background worker (its
  # own threads, a bounded queue), sent with short timeouts, and dropped when it fails.
  #
  # The browser's errors too (nzcppj0ro0): public/error_reports.js posts a diagram that did not draw
  # and the page's uncaught errors to the app's own <top>/telemetry/errors (the browser has no DSN),
  # which sends each as an event here (browser): grouped by its kind and reason, tagged with them,
  # the page's path and what the app adds (its store), at most BROWSER_PER_MINUTE a minute.
  module ErrorReports
    # The release: anfs-ui@<container.yml's version>, as Sentry names one (package@version)
    def self.release(version) = "#{UIKit.name}@#{version}"
    ENVIRONMENT = "local"
    # What a browser reports (public/error_reports.js), the most of them sent a minute, and the
    # longest of each text it sends (longer is cut)
    BROWSER_KINDS = %w[diagram script promise].freeze
    BROWSER_PER_MINUTE = 30
    BROWSER_TEXT = { "message" => 300, "page" => 200, "source" => 200, "version" => 40, "stack" => 2000 }.freeze
    @browser_sent = []
    @browser_lock = Mutex.new

    module_function

    def enabled?(env = ENV) = !env["SENTRY_DSN"].to_s.strip.empty?

    # config.ru: Sentry configured and its Rack middleware used, when enabled; the middleware, or nil.
    # version: the ui's (container.yml); transport: a test's (Sentry's DummyTransport), sent at once.
    def install(builder, version:, env: ENV, transport: nil)
      return unless enabled?(env)

      configure(env:, version:, transport:)
      builder.use Sentry::Rack::CaptureExceptions
      Sentry::Rack::CaptureExceptions
    end

    def configure(env:, version:, transport: nil)
      require "sentry-ruby"
      Sentry.init do |c|
        c.dsn = env["SENTRY_DSN"].strip
        c.release = release(version) if version
        c.environment = env.fetch("SENTRY_ENVIRONMENT", "").then { it.empty? ? ENVIRONMENT : it }
        errors_only(c)
        test_transport(c, transport) if transport
      end
    end

    # Errors only: traces are OpenTelemetry's (Anfs::Telemetry), no PII, and no Net::HTTP or Redis
    # patches (the OTLP exporters' calls are no breadcrumbs of the request)
    def errors_only(config)
      config.send_default_pii = false
      config.traces_sample_rate = nil
      config.enabled_patches = []
      config.auto_session_tracking = false
      config.sdk_logger.level = ::Logger::WARN
    end

    # A test's transport, and the events sent at once (no background worker)
    def test_transport(config, transport)
      config.transport.transport_class = transport
      config.background_worker_threads = 0
    end

    # The error_handler's: the exception to GlitchTip, in the request's scope. Nothing when off.
    def capture(error)
      return unless on?

      Sentry.capture_exception(error, tags: trace_tags)
    end

    # Whether events are sent (a DSN was set and Sentry is configured)
    def on? = defined?(Sentry) ? Sentry.initialized? : false

    # A browser's report (a Hash, as the endpoint parsed it) as an event: its reason the message,
    # its kind, the page's path and tags (the app's: its store) the tags, where the rest (line,
    # column, the script, its stack, the ui kit's version the page loaded). The event's id when
    # sent; nil when off, not a report, or over the minute's limit. now: a test's clock
    def browser(report, tags: {}, now: Process.clock_gettime(Process::CLOCK_MONOTONIC))
      said = browser_said(report)
      return unless said && browser_allowed?(now)

      Sentry.with_scope do |scope|
        scope.set_transaction_name(said["page"]) unless said["page"].empty?
        Sentry.capture_message(said["message"], level: :error, fingerprint: ["browser", said["kind"], said["message"]],
                                                tags: browser_tags(said, tags), extra: browser_extra(report, said))
      end&.event_id
    end

    # A report's texts, each cut to its length, and its kind; nil when off or not a report
    def browser_said(report)
      return unless on? && report.is_a?(Hash) && BROWSER_KINDS.include?(report["kind"])

      said = BROWSER_TEXT.to_h { |key, max| [key, browser_text(report[key], max)] }
      said.merge("kind" => report["kind"]) unless said["message"].empty?
    end

    def browser_tags(said, tags)
      { kind: said["kind"], path: said["page"], ui_kit: said["version"], **tags }
        .transform_values { it.to_s[0, 200] }.reject { |_, value| value.empty? }
    end

    def browser_extra(report, said)
      { line: browser_number(report["line"]), column: browser_number(report["column"]),
        source: said["source"], stack: said["stack"] }.reject { |_, value| value.nil? || value == "" }
    end

    def browser_text(value, max) = value.is_a?(String) ? value.strip[0, max] : ""
    def browser_number(value) = value.is_a?(Integer) && value.positive? ? value : nil

    # At most BROWSER_PER_MINUTE in the last minute, for the process
    def browser_allowed?(now)
      @browser_lock.synchronize do
        @browser_sent.reject! { now - it >= 60 }
        next false if @browser_sent.size >= BROWSER_PER_MINUTE

        @browser_sent << now
        true
      end
    end

    # The minute's count forgotten (the tests')
    def browser_reset! = @browser_lock.synchronize { @browser_sent.clear }

    # The request's trace id (Anfs::Telemetry's span), so the issue leads to its trace in Tempo
    def trace_tags
      return {} unless defined?(OpenTelemetry::Trace)

      context = OpenTelemetry::Trace.current_span.context
      context.valid? ? { trace_id: context.hex_trace_id } : {}
    end
  end
end
