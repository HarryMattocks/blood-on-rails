# CLUB_COLLECTIONS=own: Rails' collection cache is a store of the club's own, not Rails.cache.
if ENV["CLUB_COLLECTIONS"] == "own"
  Rails.application.config.to_prepare { ActionView::PartialRenderer.collection_cache = ClubFragments.store }
end
