# Where an asset comes from, as a policy names it: its address joined to the request's, the directory of assets in it,
# and a digest; the last answer kept in a module's attribute; a key as the cache makes it.
class SourcesController < ApplicationController
  allow_unauthenticated_access

  def show
    assets = File.join(config.relative_url_root.to_s, Rails.application.config.assets.prefix, "")
    url = URI.join(request.base_url, params[:to].presence || "/assets/app.js")
    origin = url.origin == request.base_url ? request.host_with_port : url.origin
    directory = url.path[0, url.path.rindex(assets) + assets.length] if url.path.include?(assets)
    key = [ params[:to].to_s, request.base_url ]
    last_key, last = SourceMemo.last
    fresh = last_key != key
    SourceMemo.last = [ key, "#{origin}#{directory || url.path}" ].freeze if fresh
    open = ActiveRecord::Base.connection_pool.with_connection(&:transaction_open?)
    render plain: [ origin, directory.inspect, url.path, assets, Digest::SHA256.base64digest(url.path), open,
                    ActiveSupport::Cache.expand_cache_key([ "a", params[:to].to_s, 1 ]), fresh, last.inspect, File.join("a/", "/b", "", "c") ].join(" | ")
  end
end
