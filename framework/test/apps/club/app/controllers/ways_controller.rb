# Ways to a page: a route of the app's own making (direct), links whose host and port come from the request unless the
# app gives them, a layout for one action only, a path joined as Pathname joins it, and sizes in bytes.
class WaysController < ApplicationController
  allow_unauthenticated_access
  layout "application", only: :show

  def show
    @size = params[:mb].to_i.clamp(0, 9).megabytes
  end

  def plain
    @size = params[:mb].to_i.megabytes
    render :show
  end

  def default_url_options
    { host: params[:host].presence, port: params[:port].presence, protocol: nil }.compact_blank
  end
end
