#!/usr/bin/env python3
"""Fetch an already-open PR's public artifact bundle, compile its Lean
source against the pinned stack, and check axioms. Public data only."""
import json, os, re, subprocess, sys, time, urllib.request

repo, pr = sys.argv[1], sys.argv[2]
stack = os.environ.get("STACK", os.path.expanduser("~/stack"))

def get(url):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "ethpq-compile-check"}
    tok = os.environ.get("GH_TOKEN")  # default read-only Actions token, public data only
    if tok and "api.github.com" in url:
        headers["Authorization"] = f"Bearer {tok}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()

meta = json.loads(get(f"https://api.github.com/repos/{repo}/pulls/{pr}"))
head_repo, head_sha = meta["head"]["repo"]["full_name"], meta["head"]["sha"]
files = json.loads(get(f"https://api.github.com/repos/{repo}/pulls/{pr}/files?per_page=100"))
arts = [f["filename"] for f in files if f["filename"].startswith("research/artifacts/") and f["filename"].endswith(".json")]
assert arts, f"no artifact bundle in PR files: {[f['filename'] for f in files]}"
art = json.loads(get(f"https://raw.githubusercontent.com/{head_repo}/{head_sha}/{arts[0]}"))
source, theorem = art["source"], art["theorem"]
print(f"PR {repo}#{pr} head {head_sha[:12]} artifact {arts[0]} theorem {theorem} source {len(source)}B")

work = "/tmp/bundle-check"; os.makedirs(work, exist_ok=True)
path = os.path.join(work, "Bundle.lean")
with open(path, "w") as f:
    for imp in art.get("imports", []):
        if f"import {imp}" not in source:
            f.write(f"import {imp}\n")
    f.write(source)
    if not source.endswith("\n"): f.write("\n")
    f.write(f"\n#print axioms {theorem}\n")

import glob
lib_dirs = [f"{stack}/extra-lean/lib", f"{stack}/full-lean/.lake/build/lib/lean",
            f"{stack}/riscv-zkvm/.lake/build/lib/lean"]
lib_dirs += sorted(glob.glob(f"{stack}/full-lean/.lake/packages/*/.lake/build/lib/lean"))
lib_dirs += sorted(glob.glob(f"{stack}/leanvm/formal/*/.lake/build/lib/lean"))
lib_dirs += sorted(glob.glob(os.path.expanduser("~/.elan/toolchains/*/lib/lean")))
env = dict(os.environ)
env["PATH"] = os.path.expanduser("~/.elan/bin") + ":" + env.get("PATH", "")
env["LEAN_PATH"] = ":".join(d for d in lib_dirs if os.path.isdir(d))
t0 = time.time()
p = subprocess.run(["lean", path], env=env, capture_output=True, text=True, timeout=1800)
dt = time.time() - t0
out = p.stdout + p.stderr
print(out[-4000:])
print(f"compile_exit={p.returncode} compile_secs={dt:.1f}")
allowed = {"propext", "Classical.choice", "Quot.sound"}
m = re.search(r"depends on axioms: \[([^\]]*)\]", out)
axioms = {a.strip() for a in m.group(1).split(",") if a.strip()} if m else set()
no_axioms = "does not depend on any axioms" in out
ok = p.returncode == 0 and (no_axioms or (m and axioms <= allowed)) and "sorryAx" not in out
print(f"axioms={sorted(axioms)} verdict={'PASS' if ok else 'FAIL'}")
with open(os.environ.get("GITHUB_STEP_SUMMARY", "/dev/null"), "a") as f:
    f.write(f"### {repo}#{pr} `{theorem}`\n- verdict: **{'PASS' if ok else 'FAIL'}**\n"
            f"- compile: {dt:.1f}s exit {p.returncode}\n- axioms: {sorted(axioms) or 'none'}\n")
sys.exit(0 if ok else 1)
