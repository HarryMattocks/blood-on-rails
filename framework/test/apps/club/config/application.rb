require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# Gems that hook into every controller, for the test of what compiled code makes of them (CLUB_GEMS=1). They are
# required here, before the app is made, so that what they add at the start is added.
if ENV["CLUB_GEMS"] == "1"
  require "audited"
  require "wicked_pdf"
end
# Records found by their slugs (CLUB_FRIENDLY=1).
require "friendly_id" if ENV["CLUB_FRIENDLY"] == "1"
# Sentry, with its own middleware around every request (CLUB_SENTRY=1).
if ENV["CLUB_SENTRY"] == "1"
  require "sentry-ruby"
  require "sentry-rails"
end

module Club
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1
    # A house that began before 8.1 still has its hidden fields say autocomplete="off" (CLUB_HIDDEN=said).
    config.action_view.remove_hidden_field_autocomplete = false if ENV["CLUB_HIDDEN"] == "said"

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # The club's languages: English, and French and Arabic beside it.
    config.i18n.available_locales = %i[en fr ar]
    config.i18n.default_locale = :en

    # Don't generate system test files.
    config.generators.system_tests = nil
  end
end

# As in an app whose key generator is made before its settings are applied: the keys of its cookies are then derived
# with the digest Rails used before 7.0, whatever its settings say afterwards.
Rails.application.key_generator if ENV["CLUB_EARLY_KEYS"].present?
