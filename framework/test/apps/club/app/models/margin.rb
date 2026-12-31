# What a page writes in its margin, kept for a minute: the page gives the markup as a block, and what is kept is
# the markup as the page made it. A block that makes nothing is kept as NONE, and read as nothing.
module Margin
  NONE = :__margin_none__

  module_function

  def kept(key, *parts, expires_in: 60)
    return yield unless key.present?

    raw = Rails.cache.fetch([ "margin", key, *parts ].join("/"), expires_in:) do
      value = yield
      value.nil? ? NONE : value
    end
    raw == NONE ? nil : raw
  end
end
