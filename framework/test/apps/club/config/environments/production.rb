require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Where attached files are kept (config/storage.yml).
  config.active_storage.service = :local if config.respond_to?(:active_storage)
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  config.assume_ssl = true

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  # Solid Cache, in the app's database. CLUB_CACHE names another store for a test run (memory_store, null_store).
  # CLUB_CACHE=file: files under tmp, a store compiled code does not keep things in.
  config.cache_store = ENV["CLUB_CACHE"] == "file" ? [ :file_store, Rails.root.join("tmp/cache/club-files").to_s ] : (ENV["CLUB_CACHE"].presence&.to_sym || :solid_cache_store)

  # Replace the default in-process and non-durable queuing backend for Active Job.
  # config.active_job.queue_adapter = :resque
  # With CLUB_QUEUE=1 the jobs are Solid Queue's, in the app's database or in the one CLUB_QUEUE_DB names; without
  # it they are run in the process, as Rails does when nothing is set.
  if ENV["CLUB_QUEUE"] == "1"
    config.active_job.queue_adapter = :solid_queue
    config.solid_queue.connects_to = { database: { writing: :queue } }
  end

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Set host to be used by links generated in mailer templates.
  config.action_mailer.default_url_options = { host: "example.com" }

  # Specify outgoing SMTP server. Remember to add smtp/* credentials via bin/rails credentials:edit.
  # config.action_mailer.smtp_settings = {
  #   user_name: Rails.application.credentials.dig(:smtp, :user_name),
  #   password: Rails.application.credentials.dig(:smtp, :password),
  #   address: "smtp.example.com",
  #   port: 587,
  #   authentication: :plain
  # }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # The names the club answers to. Each house adds its own (CLUB_HOSTS); the health check is open to all.
  config.hosts = [ "blog.test", ".club.test", "club.test:8443", *ENV.fetch("CLUB_HOSTS", "").split(",") ]
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
  # A house that answers to any name (CLUB_ANY_HOST=1) has no list at all.
  config.hosts.clear if ENV["CLUB_ANY_HOST"] == "1"
end
