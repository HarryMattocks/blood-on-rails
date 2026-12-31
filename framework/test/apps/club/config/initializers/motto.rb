# A setting the app makes for itself, read where a page is made.
Rails.application.config.club_motto = ENV["CLUB_MOTTO"].presence || "Read, then talk"
