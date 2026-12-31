# A log beside the app's own, where a house keeps one (CLUB_NO_SIDE=1: none): an object of a gem, another at each start.
SIDE_LOG = ENV["CLUB_NO_SIDE"] ? nil : Logger.new(nil)
