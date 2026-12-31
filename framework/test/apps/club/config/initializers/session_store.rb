# The club's sessions are in the cookie, as Rails keeps them, with one rule more: the cookie is written only when what
# the session holds has changed (or it was reset). Rails' own store writes it on every answer that read the session.
class CalmCookieStore < ActionDispatch::Session::CookieStore
  SEEN = "club.session.seen"

  def load_session(req)
    super.tap { |_, data| req.set_header(SEEN, data.deep_dup) }
  end

  private
    def commit_session?(req, session, options)
      super && (options[:renew] || options[:drop] || !req.has_header?(SEEN) || session.to_hash.compact != req.get_header(SEEN).to_h.compact)
    end
end

# CLUB_SESSIONS=db keeps them in the database instead, as activerecord-session_store does: the cookie holds the
# session's id and lasts thirty days from each answer that looked at the session. The club's own `sessions` are its
# sign-ins, so these have a table of their own.
if ENV["CLUB_SESSIONS"] == "db"
  require "active_record/session_store"
  ActiveSupport.on_load(:active_record) { ActiveRecord::SessionStore::Session.table_name = "kept_sessions" }
  Rails.application.config.session_store :active_record_store, key: "_club_session", httponly: true, expire_after: 30.days
# CLUB_SESSION_ENDS=years or hours: Rails' own cookie store, the cookie written again on every answer and ending
# twenty years or two hours on.
elsif ENV["CLUB_SESSION_ENDS"].present?
  Rails.application.config.session_store :cookie_store, key: "_club_session", expire_after: ENV["CLUB_SESSION_ENDS"] == "years" ? 20.years : 2.hours
elsif ENV["CLUB_PLAIN_SESSIONS"] != "1"
  Rails.application.config.session_store CalmCookieStore, key: "_club_session"
end
