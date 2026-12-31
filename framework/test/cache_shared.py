# cache_shared.py RAILS_PORT COMPILED_PORT: the club served twice on ONE database, so that the cache is shared.
# What one writes the other must read, entry by entry, with expiry; a count and a rate limit must run on through
# requests that go to Rails and to compiled code in turn. Prints what fails; exits 1 if anything does.
import http.client, sys, time, urllib.parse as U
R, C = int(sys.argv[1]), int(sys.argv[2])
bad = n = 0
def ask(port, path, h={}):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
    hs = {"Host": "blog.test", "X-Forwarded-Proto": "https", "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"}; hs.update(h)
    c.request("GET", path, headers=hs); r = c.getresponse(); return r.status, r.read().decode("utf8", "replace")
def want(what, got, wanted):
    global bad, n
    n += 1
    if got != wanted: bad += 1; print("FAIL", what, "\n   wanted", repr(wanted), "\n   got   ", repr(got))
name = {R: "Rails", C: "compiled"}
kinds = ["text", "number", "big", "small", "float", "pages", "titles", "shelf", "long", "flag", "none", "pair", "moment", "state", "zoned", "far", "day", "days", "moments", "set", "noset", "html"]
# Made by one, found by the other, each kind, both ways. The value is the first line, made/found the second.
for first, then, key in ((R, C, "r1"), (C, R, "c1")):
    # Three of the kinds are kept under one key whatever is asked: gone before the second round.
    for fixed in ("desk/titles", "desk/shelf", "desk/pages/7"): ask(first, "/library/kept?of=gone&key=" + fixed)
    for k in kinds:
        p = "/library/kept?of=%s&key=%s%s" % (k, key, k)
        s1, b1 = ask(first, p); s2, b2 = ask(then, p)
        want("%s made by %s" % (k, name[first]), (s1, b1.split("\n")[-1]), (200, "made"))
        want("%s found by %s" % (k, name[then]), (s2, b2), (200, b1.rsplit("\n", 1)[0] + "\nfound"))
# A page the compiled shelf keeps on its way out is found by Rails, whole and with its mark.
import hashlib
s, page = ask(C, "/library/shelved?n=77&keep=1")
mark = "%d bytes, W/\"%s\", with content-type=text/html; charset=utf-8; x-shelf-row=row 77, fresh for 60s and stale 154s more" % (len(page.encode()), hashlib.sha256(page.encode()).hexdigest()[:32])
want("a page shelved by compiled", ask(R, "/library/shelf?n=77"), (200, mark))
want("and read back by compiled", ask(C, "/library/shelf?n=77"), (200, mark))
s, page = ask(R, "/library/shelved?n=78&keep=1")
want("a page shelved by Rails, read by compiled", ask(C, "/library/shelf?n=78"), ask(R, "/library/shelf?n=78"))
# write, read, exist?, delete across the two.
for a, b, key in ((R, C, "wr"), (C, R, "wc")):
    q = "&key=" + key
    want("nothing yet", ask(b, "/library/kept?of=read" + q)[1], "nothing\nfound")
    want("write by " + name[a], ask(a, "/library/kept?of=write&value=" + U.quote("caf\u00e9 & co") + q)[1], "true\nfound")
    want("read by " + name[b], ask(b, "/library/kept?of=read" + q)[1], "caf\u00e9 & co\nfound")
    want("exist? by " + name[b], ask(b, "/library/kept?of=there" + q)[1], "true\nfound")
    want("delete by " + name[b], ask(b, "/library/kept?of=gone" + q)[1], "true\nfound")
    want("gone for " + name[a], ask(a, "/library/kept?of=read" + q)[1], "nothing\nfound")
    want("delete again by " + name[a], ask(a, "/library/kept?of=gone" + q)[1], "false\nfound")
    # A version: kept by one, asked for by the other with the same and with another.
    want("versioned write by " + name[a], ask(a, "/library/kept?of=note&value=7&v=1" + q)[1], "true\nfound")
    want("same version by " + name[b], ask(b, "/library/kept?of=noted&v=1" + q)[1], "7\nfound")
    want("other version by " + name[b], ask(b, "/library/kept?of=noted&v=2" + q)[1], "nothing\nfound")
    # Only once: the second, whoever it is, is told no.
    want("once by " + name[a], ask(a, "/library/kept?of=once" + q)[1], "true\nfound")
    want("once more by " + name[b], ask(b, "/library/kept?of=once" + q)[1], "false\nfound")
# A count that runs on through both.
total = 0
for i, (port, of, by) in enumerate([(R, "count", 1), (C, "count", 1), (C, "count", 40), (R, "count", 5), (C, "less", -2), (R, "less", -2), (C, "count", 1)]):
    total += by
    want("count step %d by %s" % (i, name[port]), ask(port, "/library/kept?of=%s&key=shared%s" % (of, "&by=%d" % by if of == "count" else ""))[1], "%d\nfound" % total)
# A request that counts and writes and then has to go to Rails: nothing of it may stay behind, so that Rails does it
# once. Without Rails behind the compiled server (this test) the request fails there, and nothing is counted at all.
before = int(ask(R, "/library/kept?of=count&key=slip")[1].split("\n")[0])
s, b = ask(C, "/library/kept?of=slip&key=slip")
done = 1 if s == 200 else 0
want("count after a request handed over", ask(R, "/library/kept?of=count&key=slip")[1], "%d\nfound" % (before + done + 1))
want("written once after a request handed over", ask(R, "/library/kept?of=once&key=slip")[1], "%s\nfound" % ("false" if done else "true"))
want("a write of a request handed over", ask(R, "/library/kept?of=read&key=slip")[1], "%s\nfound" % ("slipped" if done else "nothing"))
# Expiry: what lasts two seconds is found at once and made again afterwards, by whoever asks.
for a, b, key in ((R, C, "er"), (C, R, "ec")):
    p = "/library/kept?of=brief&key=" + key
    want("brief made by " + name[a], ask(a, p)[1], key + " for a moment\nmade")
    want("brief found by " + name[b], ask(b, p)[1], key + " for a moment\nfound")
    time.sleep(2.2)
    want("brief gone for " + name[b], ask(b, p)[1], key + " for a moment\nmade")
    want("brief found again by " + name[a], ask(a, p)[1], key + " for a moment\nfound")
# A rate limit of three a minute for one address, reached by requests to both in turn; another address is not held up.
for i, port in enumerate([R, C, R, C, R, C]):
    s, b = ask(port, "/library/knock", {"X-Forwarded-For": "203.0.113.7"})
    want("knock %d at %s" % (i + 1, name[port]), (s, b), (200, "Come in, 203.0.113.7") if i < 3 else (429, "Too many knocks from 203.0.113.7"))
for i, port in enumerate([C, R, C, C, R]):
    s, b = ask(port, "/library/knock", {"X-Forwarded-For": "203.0.113.8, 10.0.0.1"})
    want("second address, knock %d at %s" % (i + 1, name[port]), s, 200 if i < 3 else 429)
# Fragments of pages: what one side keeps, the other shows as it was kept. Every fragment on these pages carries the
# stamp of the request that made it, so the second answer must be the first one's, stamp and all (only the hand page
# writes its own stamp once more outside its fragments). A collection, and a page under the club's own `cache`, too.
import re
def same_page(t): return re.sub(r'(name="authenticity_token" value|name="csrf-token" content|name="csp-nonce" content| nonce)="[^"]*"', r'\1=""', t)
for first, then, shelf in ((R, C, "r"), (C, R, "c")):
    for p in ["/fragments", "/fragments?n=3", "/fragments/cards", "/fragments/house?house=1", "/fragments/house", "/fragments/hand", "/fragments/near", "/fragments/many", "/fragments/many?n=1", "/fragments/near?keep=1&n=4&row=2&shelf=q"]:
        q = p + ("&" if "?" in p else "?") + "shelf=" + shelf
        s1, b1 = ask(first, q + "&stamp=one"); s2, b2 = ask(then, q + "&stamp=two")
        want("fragments of %s made by %s" % (p, name[first]), (s1, "one" in b1), (200, True))
        want("fragments of %s found by %s" % (p, name[then]), (s2, same_page(b2).replace(" two</p>", " one</p>") if p.startswith("/fragments/hand") else same_page(b2)), (200, same_page(b1)))
print(n, "checks,", bad, "failed")
sys.exit(1 if bad else 0)
