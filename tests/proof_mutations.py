"""Require proof failures at the modified function, not just a failed build."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BAZEL = os.environ.get("BAZEL", "../rattle/rattle/build/bazel")


def check(pkg, crate, mutations):
    source = ROOT / pkg
    with tempfile.TemporaryDirectory(prefix="mutant_", dir=ROOT) as tmp:
        copy = Path(tmp)
        shutil.copytree(source, copy, dirs_exist_ok=True)
        target = f"//{copy.name}:{crate}"
        path = copy / "src/lib.rt"
        original = path.read_text()

        def build():
            return subprocess.run([BAZEL, "build", target], cwd=ROOT,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

        clean = build()
        if clean.returncode:
            raise SystemExit(clean.stdout)
        for before, after, function, *goals in mutations:
            goal = goals[0] if goals else "loop-"
            if original.count(before) != 1:
                raise SystemExit(f"mutation site changed: {before}")
            path.write_text(original.replace(before, after))
            result = build()
            if (not result.returncode or f"error: `{function}` has goals" not in result.stdout
                    or f"goal {goal}" not in result.stdout):
                raise SystemExit(f"unexpected mutation result for {after}\n{result.stdout}")
            print(f"PASS proof rejected {crate}: {before} -> {after}", flush=True)


check("axis", "xmlaxis", [
    ("deep && reached", "reached", "select"),
    ("reached && row.2", "row.2", "select"),
    ("row.1 ||", "row.2 ||", "select"),
])
check("html", "htmlscan", [
    ("byte == 39", "byte == 38", "tag_end"),
    ("byte == 34", "byte == 35", "tag_end"),
    ("quote == byte", "quote != byte", "tag_end"),
    ("lt && byte", "!lt && byte", "closing_slash"),
    ("byte >= 65", "byte > 65", "ascii_lower"),
])
check("records", "records", [
    ("kind == 1 { 13", "kind == 1 { 12", "header_width", "returns"),
    ("out.push(bytes[2])", "out.push(bytes[1])", "append_header", "returns"),
    ("child - start > 13", "child - start >= 13", "seal", "returns"),
    ("if byte == 0", "if byte == 1", "field_len"),
    ('name == b"*"', 'name == b"?"', "candidate", "returns"),
    ("mode == 2", "mode == 4", "matches_field", "returns"),
    ("if boundary &&", "if !boundary &&", "contains_word"),
])
