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

Rails.application.config.session_store CalmCookieStore, key: "_club_session" unless ENV["CLUB_PLAIN_SESSIONS"] == "1"
