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

  def plain
    @size = params[:mb].to_i.megabytes
    render :show
  end

  def default_url_options
    { host: params[:host].presence, port: params[:port].presence, protocol: nil }.compact_blank
  end
end
