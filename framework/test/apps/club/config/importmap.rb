pin "application"
pin "desk"
pin "lamp"
# Preloaded for one entry point only, where CLUB_SOME_PRELOAD=1 says so.
pin "shelf", to: "lamp.js", preload: "desk" if ENV["CLUB_SOME_PRELOAD"] == "1"
