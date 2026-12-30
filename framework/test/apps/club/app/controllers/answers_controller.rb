class AnswersController < ApplicationController
  allow_unauthenticated_access
  after_action :sign, unless: -> { params[:how] == "plain" }

  def show
    how = params[:how].to_s
    if how == "public"
      expires_in 10.minutes, public: true
    elsif how == "stale"
      expires_in 90, public: true, stale_while_revalidate: 1.hour, stale_if_error: 1.day, must_revalidate: true
    elsif how == "private"
      expires_in 5.minutes
    elsif how == "zero"
      expires_in 0, public: true
    elsif how == "forever"
      expires_in 1.year, public: true, immutable: true
    elsif how == "none"
      no_store
    elsif how == "now"
      expires_now
    elsif how == "both"
      expires_in 1.hour, public: true
      no_store
    elsif how == "back"
      no_store
      expires_in 1.hour
    elsif how == "written"
      response.headers["Cache-Control"] = "public, max-age=60, s-maxage=300, stale-if-error=5"
    elsif how == "mixed"
      response.headers["Cache-Control"] = "public, max-age=60, s-maxage=300, no-cache"
      response.cache_control[:must_revalidate] = true
    elsif how == "replaced"
      expires_in 1.hour, public: true
      response.cache_control.replace(private: true, no_store: true)
    elsif how == "bare"
      response.headers.delete("X-Frame-Options")
      response.headers["X-XSS-Protection"] = "1; mode=block"
      response.headers["X-Again"] = "one"
      response.headers["x-again"] = "two"
      response.headers.merge!("X-Count" => 3, "Referrer-Policy" => "no-referrer")
    elsif how == "left"
      request.session_options[:skip] = true
    elsif how == "status"
      response.status = 203
    elsif how == "gone"
      return head(:gone)
    end
    @facts = "#{request.get?} #{request.head?} #{request.host} #{request.request_method} #{request.method} #{flash.empty?} #{request.format.html?} #{request.referer.presence || "no referer"}"
  end

  private
    def sign
      response.headers["X-Signed"] = "#{response.status} #{response.successful?} #{response.redirect?} #{response.headers["X-Again"]} #{response.headers["Set-Cookie"].blank?}"
      response.headers["X-Kept"] = response.cache_control[:public] ? "shared" : "own" if response.cache_control.any?
    end
end
