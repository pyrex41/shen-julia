"""Prepare verified upstream inputs in the temporary Bifrost checkout."""
import os
from pathlib import Path

v = os.environ["SHEN_KERNEL"]
src = Path(os.environ["BIFROST_KERNEL"])
sha = os.environ["BIFROST_SHA256"]
if (src / "VERSION").read_text().strip() != v:
    raise SystemExit("kernel version mismatch")

def edit(name, old, new):
    path = Path(name)
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"review changed anchor in {name}: {old}")
    path.write_text(text.replace(old, new))

tests, extensions = map(int, os.environ["SHEN_SUITE_COUNTS"].split())
if min(tests, extensions) <= 0:
    raise SystemExit("review kernel and extension counts")

import shutil
dest = Path("kernels") / v
dest.mkdir()
for name in ("klambda", "lib", "sources", "tests", "extensions"):
    shutil.copytree(src / name, dest / name)
anchor = "const KERNELS = ["
edit("src/Kernels.jl", anchor, anchor + f'\n    "{v}" => "{sha}",')
# Reuse the regression expectations only while the regression files match.
import json
previous = json.loads(Path("bifrost-upgrade.json").read_text())["baseline"]
baseline = Path("kernels") / previous / "tests"
for name in ("regressions", "runme.shen"):
    old, new = baseline / name, src / "tests" / name
    def snapshot(path):
        if path.is_file():
            return path.read_bytes()
        return {p.name: p.read_bytes() for p in path.glob("*.shen")}
    if snapshot(old) != snapshot(new):
        raise SystemExit("review changed regression suite")
anchor = "const EXPECTED = Dict("
row = f'    "{v}" => (kerneltests = {tests}, regressions = ["factoriser-cond.shen" => 9, "long-forms.shen" => 6], extensions = {extensions}),'
edit("bin/test_expectations.jl", anchor, anchor + "\n" + row)
