# early_cookie.py KEY_HEX COOKIE_FILE OUT_FILE: the signed cookie of COOKIE_FILE signed again with another key, for the
# club served with CLUB_EARLY_KEYS=1 (config/application.rb): an app whose key generator is made before its settings
# are applied derives its cookie keys with SHA-1, whatever its settings say. KEY_HEX is what that app gives for
# Rails.application.key_generator.generate_key("signed cookie"). The asks then sign in with OUT_FILE's cookie, and
# compiled code must know the reader as Rails does: its keys come from the app at each start, not from a rule here.
import hmac, sys, urllib.parse
key, src, out = bytes.fromhex(sys.argv[1]), sys.argv[2], sys.argv[3]
body = urllib.parse.unquote(open(src).read().strip()).split("--")[0]
open(out, "w").write(urllib.parse.quote(body, safe="") + "--" + hmac.new(key, body.encode(), "sha1").hexdigest())
