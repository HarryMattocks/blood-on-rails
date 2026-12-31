# What a page writes in its margin, kept for a minute: the page gives the markup as a block, and what is kept is
# the markup as the page made it.
module Margin
  def self.kept(key, *parts, expires_in: 60) = Rails.cache.fetch([ "margin", key, *parts ].join("/"), expires_in:) { yield }
end
