# The club's content security policy. Scripts need the nonce of the request, which is in the header and in the page
# (csp_meta_tag). Pictures also come from the house's own picture server.
Rails.application.configure do
  # Sources that are code, asked for each answer: a page in HTML may load more than a file or a piece of JSON does.
  html = -> { try(:response)&.media_type == "text/html" }
  players = -> { "https://players.example.com" if instance_exec(&html) }
  kind_of = ->(kind) { -> { instance_exec(&html) ? [ "https://#{kind}.example.com", "https://#{kind}-2.example.com" ] : [] } }
  # CLUB_CSP=off: a club without a policy of its own, and no nonce.
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.img_src :self, :data, ENV.fetch("CLUB_PICTURES", "https://pictures.example.com"), kind_of.(:img)
    policy.script_src :self, players
    policy.frame_src :self, players, kind_of.(:frame)
    policy.style_src :self, :unsafe_inline
    policy.report_uri ENV["CLUB_REPORTS"] if ENV["CLUB_REPORTS"].present?
  end unless ENV["CLUB_CSP"] == "off"
  unless ENV["CLUB_CSP"] == "off"
    config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
    config.content_security_policy_nonce_directives = %w[script-src]
  end
  config.content_security_policy_report_only = ENV["CLUB_REPORT_ONLY"] == "1"

  config.permissions_policy do |policy|
    policy.camera :none
    policy.microphone :none
    policy.fullscreen :self
  end
end

Rails.application.config.action_dispatch.default_headers.merge!("X-Club-House" => ENV.fetch("CLUB_HOUSE", "Club"))
