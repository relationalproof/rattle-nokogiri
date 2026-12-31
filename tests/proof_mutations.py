"""Require proof failures at the modified function, not just a failed build."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BAZEL = os.environ.get("BAZEL", "../rattle/rattle/build/bazel")


def check(pkg, crate, mutations, source_file="src/lib.rt"):
    source = ROOT / pkg
    with tempfile.TemporaryDirectory(prefix="mutant_", dir=ROOT) as tmp:
        copy = Path(tmp)
        shutil.copytree(source, copy, dirs_exist_ok=True)
        target = f"//{copy.name}:{crate}"
        path = copy / source_file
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
            constructor_types = {"emit": "Ordered", "opened": "Prefix", "leaf": "Step", "add_row": "Table"}
            if goal == "stack":
                rejected = ("grind` found no proof" in result.stdout
                            and "known.if-enter.limits ≡ cond" in result.stdout
                            and "known.loop-limits.limits ++ [ known.end.result ]" in result.stdout
                            and "proofs/Lib.antt:" in result.stdout)
            elif goal == "trailer":
                rejected = ("grind` found no proof" in result.stdout
                            and "known.after-match-scope.bytes ≡" in result.stdout
                            and "document_bytes known.args.scope" in result.stdout
                            and "proofs/Lib.antt:" in result.stdout)
            elif goal == "row-parent":
                rejected = ("expected type `Closed known.in-Some.field-0.now.1 known.loop-row.bytes" in result.stdout
                            and "but this has type `Closed (option-Option-make-None" in result.stdout
                            and "proofs/Lib.antt:" in result.stdout)
            elif goal in ("decision", "layout"):
                rejected = (f"{source_file}:" in result.stdout
                            and f"| {function} " in result.stdout
                            and "the goal fails" in result.stdout)
            elif goal == "sentinel":
                rejected = (f"{source_file}:" in result.stdout
                            and "this `base` lands at index" in result.stdout
                            and "Built source source (0 ∷ []) []" in result.stdout)
            elif goal in constructor_types:
                # A hand-written proof fails at the corresponding constructor.
                rejected = (f"error: this `{goal}` lands at index" in result.stdout
                            and f"expected type `{constructor_types[goal]}" in result.stdout
                            and "proofs/Lib.antt:" in result.stdout)
            else:
                rejected = (f"error: `{function}` has goals" in result.stdout
                            and f"goal {goal}" in result.stdout)
            if not result.returncode or not rejected:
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
    ("byte <= b'Z'", "byte < b'Z'", "already_lower"),
])
check("records", "records", [
    ("key == wanted", "key != wanted", "value_offset", "returns"),
    ("prior >= row", "prior > row", "open_element", "returns"),
    ("first > start", "first >= start", "open_element", "returns"),
    ("path.len() >= 128", "path.len() > 128", "open_element", "returns"),
    ("if !close { return Some(start);", "if !close { return Some(child);", "select_owner", "returns"),
    ("if let Some(_) = parent", "if let None = parent", "select_owner", "returns"),
    ("row == wanted", "row != wanted", "parent_step", "returns"),
    ("Some((true, start, child))", "Some((true, child, start))", "parent_step", "returns"),
    ("if parent.is_some()", "if parent.is_none()", "parent_step", "returns"),
    ("end - start < width + 5", "end - start < width + 7", "seal_record", "returns"),
    ("out.extend_from_slice(attr.1.as_slice());", "out.extend_from_slice(attr.0.as_slice());", "append_record"),
    ("append_header(out, kind, owner);", "append_header(out, kind, 0);", "append_record", "returns"),
    ("&(start as u32).to_le_bytes()", "&(child as u32).to_le_bytes()", "output_path_step", "returns"),
    ("limits.push(end);", "limits.push(child);", "path_walk", "stack"),
    ("if hit {\n        written", "if !hit {\n        written", "output_path_step", "returns"),
    ("child * 1048576", "child * 524288", "sibling_output", "returns"),
    ("cursor = end;\n    }", "cursor = start;\n    }", "siblings"),
    ("split_at(end - cursor - 10)", "split_at(end - cursor - 9)", "output_step", "returns"),
    ("Some(at + payload.len())", "Some(at)", "emit_bytes", "returns"),
    ("active = carry;\n        cursor = next;", "active = carry;\n        cursor = start;", "walk_text"),
    ("Some((ns, value, tail))", "Some((value, ns, tail))", "index_pair", "returns"),
    ("input.split_at(4)", "input.split_at(3)", "index_header", "returns"),
    ("next == stop", "next != stop", "group_step", "returns"),
    ("kind == 3 || kind == 4", "kind == 3 || kind == 8", "group_step", "returns"),
    ("previous < stop", "previous > stop", "extend_cut", "returns"),
    ("next - start > 9", "next - start >= 9", "text_step", "returns"),
    ("depth == count", "depth != count", "path_step", "returns"),
    ("child - start <= 13 || child > end", "child - start < 13 || child > end", "path_step", "returns"),
    ("kind == 1 { 13", "kind == 1 { 12", "header_width", "returns"),
    ("bytes[2], bytes[3], 0, 0, 0, 0, 0", "bytes[1], bytes[3], 0, 0, 0, 0, 0", "append_header", "returns"),
    ("child - start > 13", "child - start >= 13", "seal", "returns"),
    ("if byte == 0", "if byte == 1", "field_len"),
    ('name == b"*"', 'name == b"?"', "candidate", "returns"),
    ("mode == 2", "mode == 4", "matches_field", "returns"),
    ("input.len() - more.len(), eligible", "0, eligible", "step", "returns"),
    ("mode == 0", "mode == 1", "step", "opened"),
    ("tail.len(), false", "tail.len(), true", "step", "leaf"),
    ("hits.push(cursor)", "hits.push(0)", "scan", "emit"),
    ("offset >= limit", "offset > limit", "survivors"),
    ("offset < first", "offset <= first", "survivors"),
    ("if boundary &&", "if !boundary &&", "contains_word"),
])
check("qualified", "qualified", [
    ("if shared_scope { 253 } else { 254 }", "if shared_scope { 254 } else { 253 }", "encode_document", "trailer"),
    ("xml::NodeKind::CDataNode => Some(4)", "xml::NodeKind::CDataNode => Some(3)", "encode_kind", "returns"),
    ("append_record(bytes, tag, owner,", "append_record(bytes, tag, 0,", "encode_body", "returns"),
    ("Some(budget - (count + 1))", "Some(budget - count)", "encode_body", "returns"),
    ("bytes.as_mut_slice(), start, end, false", "bytes.as_mut_slice(), start, end, true", "encode_body", "returns"),
    ("&mut path, row.1)?", "&mut path, None)?", "encode_rows", "row-parent"),
    ("byte == 58", "byte == 59", "colon", "returns"),
    ("value.len() > 1024", "value.len() >= 1024", "scope_attr", "returns"),
    ("child && prefix", "prefix", "scope_row"),
    ("info = scope_row(info, row);", "info = scope_row((false, false, false, false), row);", "scopes"),
    ("index += 1;", "index += 0;", "shared"),
    ("ordinal == 0", "ordinal != 0", "append_slot", "returns"),
    ("ids.push(id);", "ids.push(0);", "sample_table", "add_row"),
    ("else { Some(0) }", "else { Some(1) }", "observe", "returns"),
    ("if id > 16", "if id >= 16", "intern", "returns"),
    ("copy_bytes(attr.1.as_slice())", "copy_bytes(attr.0.as_slice())", "copy_fields"),
    ("return slot;", "return 0;", "candidate", "returns"),
    ("slot += 1;", "slot += 0;", "candidate"),
    ("if tag != name", "if tag == name", "same_shape", "returns"),
    ("other.0.as_slice()", "other.1.as_slice()", "same_shape", "returns"),
    ("field(out, value.1.as_slice())", "field(out, value.0.as_slice())", "append_rebound"),
    ("append_word(out, index);", "append_word(out, 0);", "append_cached", "returns"),
    ("if !hit { return; }", "if hit { return; }", "append_hit", "returns"),
    ("Some((id, more, eligible", "Some((more, more, eligible", "match_row", "returns"),
    ("append_word(out, ordinal);", "append_word(out, 0);", "append_entry", "returns"),
    ("ordinal += 1", "ordinal += 0", "append_index"),
    ("field(out, attr.2.as_slice())", "field(out, attr.1.as_slice())", "append_attrs"),
    ("out.extend_from_slice(&bytes);", "out.extend_from_slice(&[bytes[0], bytes[1], bytes[1], bytes[3]]);", "append_word", "returns"),
    ("(true, xml::NsMatch", "(false, xml::NsMatch", "select", "returns"),
    ("uri == wanted && (name", "uri != wanted && (name", "accepts", "returns"),
    ("present || value", "present && value", "attribute", "returns"),
    ("Uri(uri), local", "Uri(local), uri", "select", "returns"),
])

# Mutate the interpretation, independently of the scanner implementation.
check("qualified", "qualified", [
    ("code (Some Word) = 3", "code (Some Word) = 2", "one_field Word", "decision"),
    ("code (Some Equal) = 2", "code (Some Equal) = 1", "one_field Equal", "decision"),
    ("Some (i + length xs)", "Some (i + length xs + 1)", "delimited _ _ _ empty", "decision"),
    ("drop 8 (drop 5 xs)", "drop 7 (drop 5 xs)", "seal_prefix []", "decision"),
], source_file="proofs/Decisions.antt")

check("qualified", "qualified", [
    ("cond (eqb tag 1) 8 4", "cond (eqb tag 1) 7 4", "seal_chunk row", "layout"),
    ("view_of row ∷ source_views rows", "source_views rows ++ [ view_of row ]", "  (ih.0, rw total", "layout"),
    ("Built source rest (0 ∷ body)", "Built source rest (1 ∷ body)", "encoded_layout", "sentinel"),
], source_file="proofs/Layout.antt")

# XML lexical guarantees must follow from the parser, including references.
check("qualified", "qualified", [
    ("→ c ≢ 0 → nonzero", "→ c ≡ 0 → nonzero", "encoded", "layout"),
    ("reference bs ≢ Some 0", "reference bs ≢ Some 38", "expansion", "layout"),
], source_file="proofs/Lexical.antt")
check("qualified", "qualified", [
    ("(name ≡ t.1) × (attrs ≡ t.2)", "(name ≡ t.3) × (attrs ≡ t.2)", "ending", "layout"),
], source_file="proofs/Parsed.antt")

# Location packing and the reader's projection are independent obligations.
check("qualified", "qualified", [
    ("packed % 16777216 ≡ at", "packed % 8388608 ≡ at", "unpack_location", "layout"),
    ("packed / 16777216 % 256", "packed / 16777216 % 255", "unpack_location", "layout"),
], source_file="proofs/Lib.antt")
