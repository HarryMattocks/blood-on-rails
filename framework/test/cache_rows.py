# cache_rows.py A.sqlite3 B.sqlite3: the rows of Solid Cache in two databases, compared entry by entry. The bytes of
# a value must be the same but for the time it expires (bytes 3 to 10, a double), which may differ by a few seconds.
import sqlite3, struct, sys
def rows(path):
    c = sqlite3.connect(path)
    return {bytes(k): (bytes(v), h, n, tk, tv) for k, v, h, n, tk, tv in c.execute("select key, value, key_hash, byte_size, typeof(key), typeof(value) from solid_cache_entries")}
a, b = rows(sys.argv[1]), rows(sys.argv[2])
# What Solid Cache notes for itself while trimming is not an entry of the app.
a, b = [{k: v for k, v in x.items() if not k.startswith(b"__solid_cache")} for x in (a, b)]
bad = 0
for k in sorted(set(a) | set(b)):
    if k not in a or k not in b:
        print("only in", sys.argv[1] if k in a else sys.argv[2], k); bad += 1; continue
    (va, ha, na, ka, ta), (vb, hb, nb, kb, tb) = a[k], b[k]
    why = []
    if ha != hb: why.append("key_hash %d %d" % (ha, hb))
    if na != nb: why.append("byte_size %d %d" % (na, nb))
    if (ka, ta) != (kb, tb): why.append("stored as %s/%s and %s/%s" % (ka, ta, kb, tb))
    if va[:3] != vb[:3] or va[11:] != vb[11:]: why.append("bytes\n   %s\n   %s" % (va.hex(), vb.hex()))
    else:
        ea, eb = struct.unpack("<d", va[3:11])[0], struct.unpack("<d", vb[3:11])[0]
        if (ea < 0) != (eb < 0) or abs(ea - eb) > float(sys.argv[3] if len(sys.argv) > 3 else 30): why.append("expires %r %r" % (ea, eb))
    if why: print(k, "; ".join(why)); bad += 1
print(len(a), "and", len(b), "entries,", bad, "different")
sys.exit(1 if bad else 0)
