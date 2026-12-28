#!/usr/bin/env python3
"""
Differential fuzzer for the Blood-on-Rails Ruby engine (old loop vs new loop checked/release vs CRuby 3.3.14).

Runs batches of hundreds of generated + mutated-seed programs per process start, isolates any
crash/hang/output/exception/backtrace/exit-status divergence, automatically delta-debug shrinks
reproducers, tracks RSS growth, and records deduplicated findings.
"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FUZZ_DIR = Path(__file__).resolve().parent
GEN_BATCH = FUZZ_DIR / "gen_batch.rb"
BATCH_WORKER = FUZZ_DIR / "batch_worker.rb"
DEFAULT_CRUBY = "/home/harry/.local/share/mise/installs/ruby/3.3.14/bin/ruby"
DEFAULT_CHECKED = "/home/harry/.local/share/bor/out-neon/fuzz_checked/bin/ruby"
DEFAULT_RELEASE = "/home/harry/.local/share/bor/out-neon/fuzz_release/bin/ruby"


def norm_text(s: str) -> str:
    s = re.sub(r"0x[0-9a-fA-F]{4,16}", "0xHEX", s)
    s = re.sub(r"#<Class:0xHEX>", "#<Class:0xHEX>", s)
    s = re.sub(r"#<Module:0xHEX>", "#<Module:0xHEX>", s)
    return s


def norm_standalone_stderr(s: str, path: str) -> str:
    out = []
    for line in s.splitlines():
        if "warning:" in line and "RUBYOPT" in line:
            continue
        line = line.replace(path, "(prog)")
        # Normalize CRuby's `<internal:numeric>:237:in `times'` to match BOR's `(prog):N:in `times'`
        line = re.sub(r"\tfrom <internal:[^>]+>:\d+:in ", "\tfrom (internal):in ", line)
        line = norm_text(line)
        out.append(line)
    return "\n".join(out)


def run_cmd(cmd, env, timeout_s):
    t0 = time.monotonic()
    try:
        p = subprocess.run(
            cmd,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout_s,
        )
        dt = time.monotonic() - t0
        return {
            "rc": p.returncode,
            "out": p.stdout.decode("utf-8", errors="replace"),
            "err": p.stderr.decode("utf-8", errors="replace"),
            "timeout": False,
            "time": dt,
        }
    except subprocess.TimeoutExpired as e:
        dt = time.monotonic() - t0
        out = e.stdout.decode("utf-8", errors="replace") if e.stdout else ""
        err = e.stderr.decode("utf-8", errors="replace") if e.stderr else ""
        return {
            "rc": -999,
            "out": out,
            "err": err,
            "timeout": True,
            "time": dt,
        }


def make_env(base_env, extra):
    env = dict(base_env)
    for k in ("BOR_GO", "BOR_GC_LIMIT", "BOR_GC_VERIFY", "RUBYOPT"):
        env.pop(k, None)
    env.update(extra)
    return env


def parse_batch_output(out: str):
    results = {}
    rss_kb = 0
    for line in out.splitlines():
        if line.startswith("OK\t"):
            parts = line.split("\t", 5)
            if len(parts) == 6:
                _, pid, pout, ecls, emsg, ebt = parts
                results[int(pid)] = (pout, ecls, emsg, ebt)
        elif line.startswith("RSS\t"):
            try:
                rss_kb = int(line.split("\t", 1)[1])
            except ValueError:
                pass
    return results, rss_kb


def read_batch_file(path: Path):
    raw = path.read_bytes()
    progs = []
    pos = 0
    n = len(raw)
    while pos < n:
        nl = raw.index(b"\n", pos)
        hdr = raw[pos:nl].decode("utf-8")
        pos = nl + 1
        pid_s, blen_s = hdr.split("\t", 1)
        blen = int(blen_s)
        src = raw[pos : pos + blen].decode("utf-8")
        pos += blen
        if pos < n and raw[pos] == 10:
            pos += 1
        progs.append((int(pid_s), src))
    return progs


def write_batch_file(path: Path, progs):
    with path.open("wb") as f:
        for pid, src in progs:
            b = src.encode("utf-8")
            f.write(f"{pid}\t{len(b)}\n".encode("utf-8"))
            f.write(b)
            f.write(b"\n")


def classify_target_result(res):
    if res["timeout"]:
        return "HANG"
    if res["rc"] < 0:
        return f"SIGNAL({-res['rc']})"
    if "blood trap:" in res["err"] or "blood trap:" in res["out"]:
        m = re.search(r"blood trap:[^\n]+", res["err"] + "\n" + res["out"])
        return f"TRAP({m.group(0) if m else 'unknown'})"
    if res["rc"] != 0:
        return f"RC({res['rc']})"
    return "OK"


def standalone_signature(res, path):
    """Normalized standalone outcome for comparing targets."""
    if res["timeout"]:
        return ("HANG", "", "", -999)
    err = res["err"]
    if "blood trap:" in err:
        m = re.search(r"blood trap:[^\n]+", err)
        return ("TRAP", m.group(0) if m else err[:200], "", res["rc"])
    if res["rc"] < 0:
        return (f"SIGNAL({-res['rc']})", err[:200], "", res["rc"])
    out = norm_text(res["out"])
    nerr = norm_standalone_stderr(err, path)
    # Extract exception class & first line if uncaught exception
    exc_line = ""
    bt_lines = []
    if res["rc"] != 0 and nerr:
        lines = [l for l in nerr.splitlines() if l.strip()]
        if lines:
            exc_line = lines[0]
            bt_lines = lines[1:8]
    return ("RUN", out, exc_line + ("\n" + "\n".join(bt_lines) if bt_lines else ""), res["rc"])


def compare_standalone(src: str, targets, timeout_s: float, gc_env: dict, tmpdir: Path):
    """Run src standalone on all targets and return (has_diff, diff_kind, details)."""
    prog_path = tmpdir / "prog.rb"
    prog_path.write_text(src, encoding="utf-8")
    pstr = str(prog_path)

    outcomes = {}
    sigs = {}
    for name, bin_path, extra_env in targets:
        cmd = [bin_path]
        if name == "cruby":
            cmd.extend(["--disable-yjit", "--disable-error_highlight", "-W0", pstr])
        else:
            cmd.extend(["-W0", pstr])
        e = dict(extra_env)
        if name != "cruby":
            e.update(gc_env)
            if name == "new-checked" and gc_env.get("BOR_GC_LIMIT"):
                e["BOR_GC_VERIFY"] = "1"
        env = make_env(os.environ, e)
        r = run_cmd(cmd, env, timeout_s)
        outcomes[name] = r
        sigs[name] = standalone_signature(r, pstr)

    ref = sigs["cruby"]
    # Check crashes/hangs/traps first on any engine target
    diffs = {}
    for name in ("old", "new-checked", "new-release"):
        if name not in sigs:
            continue
        s = sigs[name]
        if s[0] in ("HANG", "TRAP") or s[0].startswith("SIGNAL"):
            diffs[name] = s[0]
        elif s != ref:
            # Classify exact diff kind: exit_status vs stdout vs exc_msg vs backtrace
            if s[3] != ref[3]:
                diffs[name] = f"EXIT({s[3]}!=cruby:{ref[3]})"
            elif s[1] != ref[1]:
                diffs[name] = "STDOUT"
            else:
                s_lines = s[2].splitlines()
                r_lines = ref[2].splitlines()
                if (s_lines[:1] != r_lines[:1]):
                    diffs[name] = "EXC"
                else:
                    diffs[name] = "BACKTRACE"

    if not diffs:
        return False, None, {"sigs": sigs, "outcomes": outcomes, "diffs": diffs}

    # Distinguish new-loop-only vs both-loops (library/built-in)
    old_d = diffs.get("old")
    nc_d = diffs.get("new-checked")
    nr_d = diffs.get("new-release")
    if (nc_d or nr_d) and not old_d:
        scope = "NEW_LOOP"
    elif old_d and (nc_d or nr_d) and old_d != (nr_d or nc_d):
        scope = "NEW_LOOP_DIFF"
    elif old_d and not (nc_d or nr_d):
        scope = "OLD_ONLY"
    else:
        scope = "BOTH_LOOPS"

    primary = nr_d or nc_d or old_d
    # Normalize trap address/index in signature for dedup
    primary_key = re.sub(r"index \d+ out of bounds for len \d+", "index N out of bounds", primary)
    diff_kind = f"{scope}:{primary_key}"
    return True, diff_kind, {"sigs": sigs, "outcomes": outcomes, "diffs": diffs}


def shrink_program(src: str, target_diff_kind: str, targets, timeout_s: float, gc_env: dict, tmpdir: Path, max_steps=160):
    """Delta-debug shrinker preserving the exact same diff_kind."""
    lines = src.splitlines()
    steps = 0

    def still_fails(cand_src: str) -> bool:
        nonlocal steps
        if steps >= max_steps or not cand_src.strip():
            return False
        steps += 1
        ok, dk, _ = compare_standalone(cand_src, targets, min(timeout_s, 5.0), gc_env, tmpdir)
        return ok and dk == target_diff_kind

    # 1. ddmin on lines (chunks of size n/2, n/4, ..., 1)
    n = 2
    while len(lines) >= 2 and steps < max_steps:
        chunk = max(1, len(lines) // n)
        reduced = False
        i = 0
        while i < len(lines) and steps < max_steps:
            cand = lines[:i] + lines[i + chunk :]
            if cand and still_fails("\n".join(cand)):
                lines = cand
                reduced = True
                n = max(2, n - 1)
                break
            i += chunk
        if not reduced:
            if n >= len(lines):
                break
            n = min(len(lines), n * 2)

    # 2. Try shrinking large loop counts (e.g. 20.times -> 2.times -> 1.times)
    cur = "\n".join(lines)
    for pat, repl in [
        (r"\b([2-9]\d|\d{3,})\.times\b", "3.times"),
        (r"\b([4-9])\.times\b", "2.times"),
        (r"\b2\.times\b", "1.times"),
        (r"\bGC\.start\b", ""),
    ]:
        cand = re.sub(pat, repl, cur)
        if cand != cur and still_fails(cand):
            cur = cand

    # 3. Single-line removal pass after simplifications
    lines = cur.splitlines()
    changed = True
    while changed and len(lines) > 1 and steps < max_steps:
        changed = False
        for i in range(len(lines) - 1, -1, -1):
            if steps >= max_steps:
                break
            cand = lines[:i] + lines[i + 1 :]
            if cand and still_fails("\n".join(cand)):
                lines = cand
                changed = True
                break

    return "\n".join(lines)


def bisect_batch_crash(progs, target, timeout_s, gc_env, tmpdir):
    """Binary search a batch to find the single program causing a crash/hang in target."""
    name, bin_path, extra_env = target
    e = dict(extra_env)
    if name != "cruby":
        e.update(gc_env)
        if name == "new-checked" and gc_env.get("BOR_GC_LIMIT"):
            e["BOR_GC_VERIFY"] = "1"
    env = make_env(os.environ, e)

    def fails(sub):
        p = tmpdir / "bisect.batch"
        write_batch_file(p, sub)
        cmd = [bin_path]
        if name == "cruby":
            cmd.extend(["--disable-yjit", "-W0", str(BATCH_WORKER), str(p)])
        else:
            cmd.extend(["-W0", str(BATCH_WORKER), str(p)])
        r = run_cmd(cmd, env, timeout_s)
        return classify_target_result(r) != "OK"

    lo = progs
    while len(lo) > 1:
        mid = len(lo) // 2
        left, right = lo[:mid], lo[mid:]
        if fails(left):
            lo = left
        elif fails(right):
            lo = right
        else:
            # Needed interaction of both halves; return first few candidates
            return lo[:4]
    return lo


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cruby", default=DEFAULT_CRUBY)
    ap.add_argument("--checked", default=DEFAULT_CHECKED)
    ap.add_argument("--release", default=DEFAULT_RELEASE)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--start-seed", type=int, default=1)
    ap.add_argument("--target", type=int, default=10000)
    ap.add_argument("--batch-size", type=int, default=200)
    ap.add_argument("--seed-ratio", type=float, default=0.15)
    ap.add_argument("--solo-every", type=int, default=5, help="Run solo destructive tests every N batches")
    ap.add_argument("--gc-stress-every", type=int, default=4, help="Run BOR_GC_LIMIT=500 every N batches")
    ap.add_argument("--timeout", type=float, default=10.0)
    ap.add_argument("--skip-checked", action="store_true", help="Skip new-checked target (e.g. if blocked on a known bug)")
    ap.add_argument("--skip-old", action="store_true", help="Skip old loop target")
    ap.add_argument("--max-seconds", type=float, default=0.0, help="Stop after N seconds (0=no limit)")
    args = ap.parse_args()

    out_dir = Path(args.out_dir)
    findings_dir = out_dir / "findings"
    out_dir.mkdir(parents=True, exist_ok=True)
    findings_dir.mkdir(parents=True, exist_ok=True)
    log_path = out_dir / "run.log"
    stats_path = out_dir / "stats.json"

    targets = [("cruby", args.cruby, {})]
    if not args.skip_old:
        targets.append(("old", args.release, {"BOR_GO": "0"}))
    if not args.skip_checked:
        targets.append(("new-checked", args.checked, {"BOR_GO": "1"}))
    targets.append(("new-release", args.release, {"BOR_GO": "1"}))

    seen_sigs = set()
    # Load existing finding signatures so restarts don't duplicate
    for f in sorted(findings_dir.glob("*.json")):
        try:
            d = json.loads(f.read_text())
            seen_sigs.add(d["dedup_key"])
        except Exception:
            pass

    stats = {
        "started_at": time.time(),
        "total_run": 0,
        "batch_run": 0,
        "seed_run": 0,
        "solo_run": 0,
        "gc_stress_run": 0,
        "passed": 0,
        "failed_instances": 0,
        "unique_findings": len(seen_sigs),
        "by_kind": {},
        "by_prog_kind": {},
        "rss_samples": {name: [] for name, _, _ in targets},
        "last_seed": args.start_seed,
    }

    def log(msg):
        line = f"[{time.strftime('%H:%M:%S')}] {msg}"
        print(line, flush=True)
        with log_path.open("a", encoding="utf-8") as lf:
            lf.write(line + "\n")

    def record_finding(seed_id, prog_kind, src, diff_kind, info, gc_env, tmpdir):
        stats["failed_instances"] += 1
        stats["by_kind"][diff_kind] = stats["by_kind"].get(diff_kind, 0) + 1

        # Build dedup key from diff_kind + target error signature
        nr = info["sigs"].get("new-release")
        nc = info["sigs"].get("new-checked")
        od = info["sigs"].get("old")
        cr = info["sigs"].get("cruby")
        err_hint = ""
        for cand in (nr, nc, od):
            if cand and cand != cr:
                if cand[0] in ("TRAP", "HANG") or cand[0].startswith("SIGNAL"):
                    err_hint = cand[1][:120]
                elif cand[2]:
                    err_hint = cand[2].splitlines()[0][:120]
                else:
                    err_hint = f"out_len:{len(cand[1])}!={len(cr[1])}"
                break
        dedup_raw = f"{diff_kind}|{prog_kind}|{err_hint}"
        dedup_key = hashlib.sha1(dedup_raw.encode("utf-8")).hexdigest()[:12]

        if dedup_key in seen_sigs:
            return False

        # Shrink before finalizing dedup key & saving!
        log(f"  NEW failure seed={seed_id} kind={prog_kind} diff={diff_kind} -> shrinking...")
        shrunk = shrink_program(src, diff_kind, targets, args.timeout, gc_env, tmpdir)
        _, dk2, info2 = compare_standalone(shrunk, targets, args.timeout, gc_env, tmpdir)
        if dk2:
            diff_kind = dk2
            info = info2
        seen_sigs.add(dedup_key)
        stats["unique_findings"] += 1
        idx = stats["unique_findings"]

        rb_path = findings_dir / f"bug_{idx:03d}_{dedup_key}.rb"
        rb_path.write_text(shrunk + "\n", encoding="utf-8")

        report = {
            "id": idx,
            "dedup_key": dedup_key,
            "dedup_raw": dedup_raw,
            "seed": seed_id,
            "prog_kind": prog_kind,
            "diff_kind": diff_kind,
            "gc_env": gc_env,
            "diffs": info["diffs"],
            "sigs": {k: list(v) for k, v in info["sigs"].items()},
            "orig_len": len(src),
            "shrunk_len": len(shrunk),
            "rb_file": str(rb_path),
        }
        (findings_dir / f"bug_{idx:03d}_{dedup_key}.json").write_text(
            json.dumps(report, indent=2), encoding="utf-8"
        )
        log(
            f"  SAVED bug #{idx} ({dedup_key}): {diff_kind} "
            f"({len(src)}B -> {len(shrunk)}B) -> {rb_path}"
        )
        return True

    t_start = time.monotonic()
    cur_seed = args.start_seed
    batch_num = 0

    # Startup sanity check: ensure batch_worker.rb runs and returns OK + RSS on every target
    with tempfile.TemporaryDirectory(prefix="bor_fuzz_probe_") as ptmp:
        pbatch = Path(ptmp) / "probe.txt"
        write_batch_file(pbatch, [(0, "p 1 + 1")])
        for name, bin_path, extra_env in targets:
            env = make_env(os.environ, extra_env)
            cmd = [bin_path]
            if name == "cruby":
                cmd.extend(["--disable-yjit", "--disable-error_highlight", "-W0", str(BATCH_WORKER), str(pbatch)])
            else:
                cmd.extend(["-W0", str(BATCH_WORKER), str(pbatch)])
            r = run_cmd(cmd, env, 15.0)
            p_out, rss = parse_batch_output(r["out"])
            if r["rc"] != 0 or 0 not in p_out or rss <= 0:
                log(f"FATAL: target '{name}' ({bin_path}) failed startup probe: rc={r['rc']} out={r['out'][:200]!r} err={r['err'][:300]!r}")
                sys.exit(2)
            log(f"probe ok: {name} rss={rss // 1024}MB")

    with tempfile.TemporaryDirectory(prefix="bor_fuzz_") as td:
        tmpdir = Path(td)
        batch_file = tmpdir / "batch.txt"
        meta_file = tmpdir / "meta.txt"

        while stats["total_run"] < args.target:
            if args.max_seconds > 0 and (time.monotonic() - t_start) >= args.max_seconds:
                log(f"Reached --max-seconds={args.max_seconds}, stopping.")
                break

            batch_num += 1
            rem = args.target - stats["total_run"]
            bsz = min(args.batch_size, rem)
            gc_stress = (args.gc_stress_every > 0) and (batch_num % args.gc_stress_every == 0)
            gc_env = {"BOR_GC_LIMIT": "500"} if gc_stress else {}

            # Generate batch via CRuby
            g = run_cmd(
                [
                    args.cruby,
                    "--disable-yjit",
                    "-W0",
                    str(GEN_BATCH),
                    str(cur_seed),
                    str(bsz),
                    "batch",
                    str(args.seed_ratio),
                    str(batch_file),
                    str(meta_file),
                ],
                os.environ,
                30.0,
            )
            if g["rc"] != 0:
                log(f"Generator error: {g['err']}")
                sys.exit(1)

            progs = read_batch_file(batch_file)
            prog_map = {pid: src for pid, src in progs}
            meta = {}
            seed_cnt = 0
            for line in meta_file.read_text(encoding="utf-8").splitlines():
                pid_s, pkind = line.split("\t", 1)
                meta[int(pid_s)] = pkind
                stats["by_prog_kind"][pkind] = stats["by_prog_kind"].get(pkind, 0) + 1
                if pkind == "seed_mut":
                    seed_cnt += 1

            # Run batch on all targets in parallel
            batch_res = {}
            parsed = {}
            crashed_targets = []

            def run_one_target(t):
                name, bin_path, extra_env = t
                e = dict(extra_env)
                if name != "cruby":
                    e.update(gc_env)
                    if name == "new-checked" and gc_stress:
                        e["BOR_GC_VERIFY"] = "1"
                env = make_env(os.environ, e)
                cmd = [bin_path]
                if name == "cruby":
                    cmd.extend(["--disable-yjit", "--disable-error_highlight", "-W0", str(BATCH_WORKER), str(batch_file)])
                else:
                    cmd.extend(["-W0", str(BATCH_WORKER), str(batch_file)])
                b_timeout = max(args.timeout * 3.5, 20.0) if name != "new-checked" else max(args.timeout * 6.0, 45.0)
                return (name, bin_path, extra_env, run_cmd(cmd, env, b_timeout))

            with concurrent.futures.ThreadPoolExecutor(max_workers=len(targets)) as pool:
                for name, bin_path, extra_env, r in pool.map(run_one_target, targets):
                    batch_res[name] = r
                    status = classify_target_result(r)
                    p_out, rss = parse_batch_output(r["out"])
                    parsed[name] = p_out
                    if rss > 0:
                        stats["rss_samples"][name].append(rss)
                    if status != "OK":
                        crashed_targets.append((name, bin_path, extra_env, status, r))

            # Collect suspect program IDs: any diff vs cruby OR any missing ID from crashed target
            suspects = set()
            ref_map = parsed.get("cruby", {})
            for name, _, _ in targets:
                if name == "cruby":
                    continue
                tmap = parsed.get(name, {})
                for pid, ref_val in ref_map.items():
                    if pid not in tmap or tmap[pid] != ref_val:
                        suspects.add(pid)

            # For crashed/hung targets, also bisect to pinpoint the exact crashing program
            for name, bin_path, extra_env, status, r in crashed_targets:
                if name == "cruby":
                    log(f"WARNING: cruby batch failed ({status}): {r['err'][:200]}")
                    continue
                # Find the first ID after the last OK line in r["out"]
                tmap = parsed.get(name, {})
                missing = [pid for pid, _ in progs if pid not in tmap]
                if missing:
                    suspects.add(missing[0])
                else:
                    found = bisect_batch_crash(progs, (name, bin_path, extra_env), args.timeout, gc_env, tmpdir)
                    for pid, _ in found:
                        suspects.add(pid)

            # Confirm suspects standalone (limit per batch so a systemic bug doesn't stall forever)
            confirmed_fail = 0
            for pid in sorted(suspects)[:12]:
                src = prog_map[pid]
                ok, dk, info = compare_standalone(src, targets, args.timeout, gc_env, tmpdir)
                if ok:
                    confirmed_fail += 1
                    record_finding(pid, meta.get(pid, "?"), src, dk, info, gc_env, tmpdir)

            stats["total_run"] += len(progs)
            stats["batch_run"] += len(progs) - seed_cnt
            stats["seed_run"] += seed_cnt
            if gc_stress:
                stats["gc_stress_run"] += len(progs)
            stats["passed"] += len(progs) - confirmed_fail
            cur_seed += len(progs)
            stats["last_seed"] = cur_seed

            # Periodic solo destructive tests (core redef, stack overflow, callcc)
            if args.solo_every > 0 and (batch_num % args.solo_every == 0) and stats["total_run"] < args.target:
                solo_n = min(3, args.target - stats["total_run"])
                gs = run_cmd(
                    [
                        args.cruby,
                        "--disable-yjit",
                        "-W0",
                        str(GEN_BATCH),
                        str(cur_seed),
                        str(solo_n),
                        "solo",
                        "0.0",
                        str(batch_file),
                        str(meta_file),
                    ],
                    os.environ,
                    15.0,
                )
                if gs["rc"] == 0:
                    s_progs = read_batch_file(batch_file)
                    s_meta = dict(
                        l.split("\t", 1) for l in meta_file.read_text(encoding="utf-8").splitlines()
                    )
                    for pid, src in s_progs:
                        sk = s_meta.get(str(pid), "solo")
                        stats["by_prog_kind"][sk] = stats["by_prog_kind"].get(sk, 0) + 1
                        ok, dk, info = compare_standalone(src, targets, args.timeout, gc_env, tmpdir)
                        stats["total_run"] += 1
                        stats["solo_run"] += 1
                        if ok:
                            record_finding(pid, sk, src, dk, info, gc_env, tmpdir)
                        else:
                            stats["passed"] += 1
                    cur_seed += len(s_progs)
                    stats["last_seed"] = cur_seed

            if batch_num % 5 == 0 or suspects or stats["total_run"] >= args.target:
                dt = time.monotonic() - t_start
                rate = stats["total_run"] / max(dt, 0.001)
                rss_str = " ".join(
                    f"{k}:{v[-1]//1024}MB" for k, v in stats["rss_samples"].items() if v
                )
                log(
                    f"progress={stats['total_run']}/{args.target} ({rate:.0f} prog/s) "
                    f"passed={stats['passed']} fails={stats['failed_instances']} "
                    f"unique={stats['unique_findings']} gc={'500' if gc_stress else 'def'} "
                    f"rss=[{rss_str}]"
                )
                stats_path.write_text(json.dumps(stats, indent=2), encoding="utf-8")

    stats["elapsed_s"] = round(time.monotonic() - t_start, 2)
    stats_path.write_text(json.dumps(stats, indent=2), encoding="utf-8")
    log(f"DONE: {stats['total_run']} programs in {stats['elapsed_s']}s, unique findings={stats['unique_findings']}")


if __name__ == "__main__":
    main()
