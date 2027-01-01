#!/usr/bin/env python3
# far_fake.py SOCKET HOW COUNT_FILE: stands where the app's Ruby answers compiled code (bor_values.rb), to see what
# compiled code does when a call it asks for goes wrong. HOW: "silent" answers that it is there and then says nothing
# to a call; "gone" answers that it is there and closes the line when a call comes. Each call that arrives is a line
# of COUNT_FILE: a call must arrive once and never again.
import socket, struct, sys, os, time, threading
path, how, count = sys.argv[1:4]
if os.path.exists(path): os.unlink(path)
door = socket.socket(socket.AF_UNIX); door.bind(path); os.chmod(path, 0o600); door.listen(8)
def texts(q):
    n, at, out = struct.unpack_from("<I", q)[0], 4, []
    for _ in range(n):
        size = struct.unpack_from("<I", q, at)[0]; out.append(q[at + 4:at + 4 + size]); at += 4 + size
    return out
def read(line, n):
    got = b""
    while len(got) < n:
        more = line.recv(n - len(got))
        if not more: return None
        got += more
    return got
def serve(line):
    while True:
        head = read(line, 4)
        if head is None: break
        q = read(line, struct.unpack("<I", head)[0])
        if q is None: break
        kind = texts(q)[0]
        if kind == b"ping": line.sendall(struct.pack("<I", 4) + b"pong"); continue
        if kind == b"call":
            with open(count, "a") as f: f.write(b" ".join(texts(q)[1:3]).decode() + "\n")
            if how == "gone": break
            time.sleep(3600)
        else: line.sendall(b"\xff\xff\xff\xff")
    line.close()
while True:
    line, _ = door.accept()
    threading.Thread(target=serve, args=(line,), daemon=True).start()
