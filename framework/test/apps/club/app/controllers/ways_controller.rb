# Ways to a page: a route of the app's own making (direct), links whose host and port come from the request unless the
# app gives them, a layout for one action only, a path joined as Pathname joins it, and sizes in bytes.
class WaysController < ApplicationController
  allow_unauthenticated_access
  layout "application", only: :show

  def show
    @size = params[:mb].to_i.clamp(0, 9).megabytes
  end

  # The encoding Rack would answer in, of those this page knows.
  def encoding
    response.headers["X-Way"] = params[:way].presence
    render plain: Rack::Utils.select_best_encoding(%w[ gzip identity ], Rack::Utils.q_values(request.headers["Accept-Encoding"])).inspect
  end

  # A template with no handler of its own (raw.js): its text, where the request takes JavaScript.
  def raw
  end

  # What a cookie written is worth: the hash it was given (true), where a method gives it back (as Campfire's
  # restore_authentication does); and what cookies.delete gives back, the cookie that was there.
  def jar
    kept = remember_pass || false
    gone = cookies.delete(:other)
    render plain: "#{kept ? "kept" : "lost"} #{gone.inspect} #{cookies[:pass].present?} #{Current.visitor.inspect}"
  end

  # An article and its writer, as a store of the process's own may keep them (RecordSnap).
  def snap
    article, writer = RecordSnap.fetch([ "article", params[:id].to_i ]) do
      found = Article.find(params[:id])
      [ found, found.user ]
    end
    render plain: "#{article.title} by #{writer.email_address} #{article.created_at.to_i}"
  end

  def plain
    @size = params[:mb].to_i.megabytes
    render :show
  end

  # Boards with their notices loaded beforehand (has_rich_text's own scopes): the same page as without.
  def notices = render(:notices, layout: false)

  # A page kept only where no nonce is made for it (a cache of whole pages, say): the settings asked at the start.
  def nonce
    cfg = Rails.application.config
    kept = request.get? && !cfg.content_security_policy_nonce_generator && !params[:n]
    render plain: "#{kept ? "kept" : "made"} #{cfg.content_security_policy_report_only.inspect}"
  end

  def remember_pass = cookies.signed.permanent[:pass] = { value: "p#{params[:n]}", httponly: true, same_site: :lax }

  def default_url_options
    { host: params[:host].presence, port: params[:port].presence, protocol: nil }.compact_blank
  end
end
