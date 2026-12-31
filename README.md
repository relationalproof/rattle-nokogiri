# Nokogiri in Rattle

[![verify](https://github.com/relationalproof/rattle-nokogiri/actions/workflows/verify.yml/badge.svg)](https://github.com/relationalproof/rattle-nokogiri/actions/workflows/verify.yml)

An experimental native backend for the Nokogiri Ruby API on x86-64 Linux.
The installed Nokogiri 1.19.7 gem provides its Ruby classes, CSS parser,
XPath visitor and search methods. CRuby calls a Rattle shared library through
Fiddle. The loader checks out no code at runtime and leaves the gem on disk
unchanged. This independent project is unaffiliated with the Nokogiri maintainers.

**Use for evaluation only.** HTML support is a bounded subset. Passing the
Rails compatibility fixtures does not establish safe sanitization of untrusted
markup. Keep the upstream sanitizer stack for production.

## Build and verify

Use sibling checkouts of this project and Rattle. The [CI workflow](.github/workflows/verify.yml)
pins Rattle sources, checks the Linux compiler archive by SHA-256, and installs
the matching Ruby gems. The preview compiler needs x86-64-v3. Use Bazel 9.3.1,
a C toolchain, Python 3 and CRuby 3.4.13 with Fiddle.

```sh
git clone https://github.com/RattleNative/rattle.git
git -C rattle checkout --detach 7c0765227a32f948c446ee9b950e872c74937faf
git clone --recurse-submodules https://github.com/relationalproof/rattle-nokogiri.git
cd rattle-nokogiri
# Install the pinned compiler as ../rattle/rattle/build/rattle following the workflow.
gem install nokogiri:1.19.7 loofah:2.25.3 rails-html-sanitizer:1.7.2 railties:8.1.4.1 --no-document
BAZEL=bazel ./verify.sh
```

In a fresh process, require the backend before any gem that loads Nokogiri.
It supplies the extension interface and skips loading the original shared object.
The two backends run in separate processes during testing.

```sh
ruby -Ilib -rrattle_nokogiri -e '
  doc = Nokogiri.XML(%q{<r><item id="7">Tea</item></r>})
  puts doc.at_css("item").text
  puts doc.at_xpath("//item[@id=\"7\"]").text
  require "rails-html-sanitizer"
  puts Rails::HTML4::SafeListSanitizer.new.sanitize(
    "<p><b>note</b> <em>A &amp; B</em></p>", tags: %w[p b])
'
```

The output is two lines containing `Tea` followed by `<p><b>note</b> A &amp; B</p>`.
This repository targets CRuby directly. It requires no RattleRuby VM changes.

## Compatibility boundary

| Area | Implemented here | Current limits |
| --- | --- | --- |
| HTML4 | Documents, fragments, implied wrappers, common void tags, quoted and unquoted attributes, entities, comments, textarea, script and style text, simple optional end tags, UTF-8 HTML output | Partial recovery and formatting. No HTML5, foreign-content parsing or context fragments. Unterminated script and style content is rejected. |
| Rails | Real Loofah HTML4 fragments, Rails full and safe-list scrubbers, custom tag and attribute lists in fixtures | No production sanitizer guarantee. A [minimal Rails app](tests/rails_app.rb) exercises routing, controllers, ERB, custom scrubbers and HTML4 helpers without a database or network listener. |
| XML | [RattleXML](https://github.com/relationalproof/rattle-xml) DOM, elements, text, comments, CDATA, attributes, namespace declarations and prefix shadowing | No DTD, processing instructions, XML output, general recovery, transcoding or cross-document moves. Reader buffers all events and rejects namespaces. |
| Queries | CSS and XPath element paths, children and descendants, union within a common scope, attribute tests, class and ID, selected string and sibling predicates, numeric positions and last(), prefix bindings | ASCII query names and a subset of XPath functions. No variables, user handlers or arbitrary XPath expressions. |

The adapters cap input at 1 MiB and element depth at 128. XML DOM construction
budgets 65,536 entries, charging two per element plus attributes and character
nodes. HTML and Reader have their own 65,536 event and attribute budgets.
DOM namespace URIs are limited to 1,024 bytes. Search snapshots can contain
65,536 rows. The XML DOM is parsed before the adapter checks its row budget.
These limits do not bound the whole process's memory use or runtime.

For XML documents, the Rattle library converts the validated DOM
into [preorder records](native/src/arena.rt) in an immutable Ruby byte string.
Each record includes its parent and the offset following its subtree.
Elements also store the first child offset. Reading text can skip the
element name and attributes. Reading a single attribute compares keys in
place and decodes only the requested value. Presence checks avoid decoding the value. A single attribute on a lazy element keeps its value offset until read, including after detachment. A
[wrapper cache](lib/rattle_nokogiri/arena.rb) gives each accessed node one
Ruby identity. Reading element children skips text and comment wrappers.
For root and nested ranges in an unedited XML document, an undecorated
`element_children.map(&:text)` can read text directly, as can `content` and
`inner_text` projections. Wide root ranges use a single native walk while
no child wrappers exist. Accessing nodes or
editing the tree preserves the original membership and canonical wrappers.
Moving a text node keeps the caller’s wrapper attached to its new parent. Older children snapshots retain the detached text and its value at the time of the move. Appending plain text after another text node combines their contents. Both handles observe edits until one moves again. Sibling insertion and CDATA retain separate nodes. For a move without coalescing the destination reuses the original wrapper, so Ruby object identity there can differ from libxml2.
For child ranges of at least 4 KiB ending below 1 MiB, the native sibling walker packs the record, first child and subtree end into three 20-bit offsets. Smaller ranges and larger offsets use full-width Ruby reads. Character payloads share a lazy UTF-8 view while header reads use binary offsets.
For eligible snapshots, `size` and `length` cache the native sibling count without unpacking offsets or wrapping every element. The native walker still uses a temporary output buffer. Integer indexing caches packed bounds and wraps just the selected elements. Full iteration reuses the bounds.
For namespaced XML, Rattle resolves names before returning the document.
Ruby creates top-level wrappers immediately and materializes descendants
on demand. A four-byte offset per row maps index hits to records. Reading
a qualified attribute uses the scope captured when wrapping its owner.
Only matching attribute wrappers are built for namespace lookups. Each arena caches up to 128 lexical names and resolves prefixes against the current element.
If only the root declares namespaces and no descendant element has a
prefix, descendants inherit the root's bindings and defer name and
attribute decoding. Prefixed attributes can still use those bindings.

For documents of at least 32 rows beginning with the root element, the
native bridge can reuse resolved names when descendants have no namespace
declarations. RattleXML resolves the root and one sample for each combination
of tag and ordered attribute keys. Each entry keeps its own values and row
ordinal. Ruby keeps the position table packed at four bytes per row and
reads offsets only for matching ordinals. More than 16 descendant combinations or any nested declaration
selects the ordinary full resolver. These choices affect index construction
only. They do not limit the names a document can contain.

For XML without namespaces, simple whole-document descendant searches for an element name or wildcard,
optionally with one attribute presence, equality or CSS class test, scan the
records directly. Only matches and their ancestors need wrappers. Absolute child-only paths
without predicates follow checked record boundaries in Rattle. For tapes from 16 KiB up to but excluding 1 MiB, each hit carries packed record, child and end offsets. For 16 or more hits without decorators, counts, indexing and batch reads can use these offsets directly. Full iteration reuses the parent wrapper for adjacent same-depth hits. Relative
paths visit one level at a time. For qualified descendant searches with at
most one presence or equality filter, a namespaced document reuses expanded
names. The native lookup returns each matching element offset and its parent
offset together. With shared root bindings and no decorators, a selected
element can keep its parent offset until navigation or editing needs the
parent. Both offsets use the same wrapper cache. If the index exceeds the
existing output buffer, uncached searches reparse a frozen source snapshot.

On an unchanged, undecorated XML document without namespaces, NodeSet text
reads can join ordered, disjoint element ranges in one native call. Overlapping
or reordered sets use the gem's iteration order and preserve repeated text.
Individual mixed-content reads also use the native walker for ranges of at least 4 KiB when there are no decorators or edits inside the range.

`NodeSet#parent_attribute_rows("id", "href", uri)` pairs each element parent’s lexical ID with its child’s namespace-qualified link. Missing values yield nil. With shared root namespaces and a single prefix for the URI, indexed hits can read both fields without wrapping parents. For eligible queries returning at least 16 hits, the adapter keeps packed offsets until traversal. Counting and batch reads need no new child wrappers. Indexing materializes only the requested hit. Edits, decorators and ambiguous bindings use ordinary navigation.

On unchanged, undecorated documents, `map(&:text)` can read packed absolute path and shared-namespace results without wrapping every hit. Existing hit wrappers trigger ordinary iteration so singleton readers still run.

The adapter also provides `NodeSet#element_text_rows` for feeds and tables.
For an unedited `element_children` snapshot below the 20-bit offset limit,
both batch methods and joined text for multiple elements can read sibling ranges without creating Ruby nodes.
Each row contains the descendant text of each direct element child, in order.
Empty children produce empty strings and childless rows produce empty arrays.
The same eligibility rules apply to the native batch path. Other sets use
ordinary iteration. For example, the following calls produce equal results.

```ruby
items = Nokogiri.XML("<rss><item><title>Tea</title><id/></item></rss>").xpath("//item")
items.element_text_rows                         # [["Tea", ""]]
items.map { |item| item.element_children.map(&:text) }
```

For a catalog, `products.attribute_text_rows("sku")` returns the same pairs
as `products.map { |p| [p["sku"], p.text] }`. Missing values remain `nil`,
and empty values remain empty strings. An ordered selection can use the
native batch path even after unlinking entire products. Removing a descendant
within a selected product or editing attributes switches this method back
to Ruby iteration. Ordinary mixed-content `node.text` can also read the
records directly, skipping comment and child wrappers.

Structural, name and attribute edits invalidate cached selections. Edits
materialize only the local fields or sibling list needed for the change.
For unqualified XML, after removals, renames and attribute edits, simple descendant
searches can still scan the original records. They reevaluate changed nodes,
restore document order and exclude removed subtrees. Moving or inserting
nodes switches searches to the mutable tree. Lazy wrappers can retain the original bytes and previously
materialized nodes for the document lifetime. Each document caches up to
eight selections or indexes and returns independent NodeSets.

## Evidence

- [Verification](verify.sh) checks Rattle test verdicts against the exact harnesses, builds the native bridge theorem and loads the optimized shared object.
- [AnTT specifications](axis/specs/Lib.antt) cover child and descendant selection and the output length. The [HTML scanner](html/src/lib.rt) proves its quote-aware tag boundary, first closing-tag candidate offset and ASCII name folding, with bounds or length contracts. The [borrowing proof](html/proofs/Lib.antt) shows that names accepted by the lowercase check are identical to the folded bytes. The [pinned XML core](vendor/rattle-xml) has separate contracts and proofs.
- The [preorder encoder](qualified/src/lib.rt) proves the [Tape relation](qualified/specs/Lib.antt) on success. Starting from the document sentinel, each step consumes the next RattleXML row, closes intervening ancestors, uses its parent and kind, appends the record, and accounts for the element and attribute budget. The optional position table includes every row. The final step closes all remaining frames. The document assembly proof fixes the ordinal table position, its little-endian offset and the scope marker. The optional expanded-name search index is appended separately.
- The [record contracts](records/src/lib.rt) prove that each unsealed record preserves the existing tape and appends the header and NUL-terminated data. Elements additionally carry every ordered key and value and a final empty key. They specify the exact header bytes, width and placement of little-endian offset words in the reserved slots. The parent decision proof selects the matching top frame, requests closure of a mismatched frame with its original offsets, or rejects a missing parent on an empty stack. The push contract limits depth to 128, requires increasing row numbers and nonoverlapping headers, and preserves the stack on rejection. The loop invariant relates the entire input stack and tape to each successive pop and exact slot write. A successful return selects the owner at the remaining top or the document on an empty stack. A failed traversal can retain a prefix of successful closes. The in-place sealing proof fixes the slot position five bytes after the supplied record start and preserves the rest of the tape. Rejection leaves the entire buffer unchanged. Successful writes require ordered, representable offsets. Further [specifications](records/specs/Lib.antt) cover the first NUL delimiter and its bound, name and wildcard selection, attribute presence, equality and whole-word matching.
- The [direct scanner](records/src/lib.rt) checks the sentinel and query mode. Each successful record step consumes a positive number of bytes bounded by the remaining input. The [loop proof](records/proofs/Lib.antt) establishes strictly increasing result offsets between the sentinel and the end of the input. For a successful scan, the [Exact relation](records/specs/Lib.antt) accounts for the entire byte stream after the sentinel. It requires each offset exactly when its tag and accumulated attribute decisions match. This covers the supported direct modes only. It does not prove that valid XML always yields a successful scan. The scan uses a temporary vector of machine-word offsets before packing 32-bit results for Ruby.
- [Decision proofs](qualified/proofs/Decisions.antt) relate each successful scan with a nonempty name (including `*`) to a stream of decoded records. The selected offsets agree in order with RattleXML’s element predicate for no filter or one presence, equality or whole-word filter. The decoded fields reproduce the encoder’s lexical bytes through the final empty key. Conversely, `encoded_step` constructs a scanner step for an unsealed element followed by any suffix, with the exact record length and the RattleXML decision. It assumes NUL-free field data and nonempty attribute names. `closed_step` proves that the frame closer’s two offset writes at any prefix preserve that decision and record length. `stream_exact` constructs the complete ordered scan relation for any decoded stream. The [layout proof](qualified/proofs/Layout.antt) constructs that stream from every completed Tape under the lexical preconditions above. It accounts for the sentinel, every pop in the frame stack, sealed elements and leaves, and the final cursor.
- The [lexical proof](qualified/proofs/Lexical.antt) excludes NUL from scanned names and normalized XML values, including expanded character references. The [parser proof](qualified/proofs/Parsed.antt) derives `CleanRows` from a successful RattleXML `Parsed` relation. It checks nonempty attribute names and covers every emitted row, including processing instructions.
- [Scan agreement](qualified/proofs/Agreement.antt) proves uniqueness of the decoded length and view at a record boundary. Given a successful parse, a completed Tape for those rows, a nonempty query name and a successful full direct scan of its record bytes, `scan_parsed` proves that the decoded views match the source in order and the hits equal the selected offsets. The theorem excludes the optional namespace trailer. It does not establish that every input parses, every parsed tree has a tape, or the whole pipeline terminates.
- The [edit proofs](records/proofs/Edits.antt) establish that excluding a sequence of removed intervals from a record-local query preserves the surviving offsets in order and agrees with querying the remaining records. Any removed hit makes the old selection too long. Positional predicates are outside this result. The running upper bound for cuts already started at a hit preserves membership in their union. The text scan step checks that each jump advances and stays within its enclosing range. The child-path step contract checks bounds, progress and the choice to skip, emit or descend.
- The [qualified selector](qualified/src/lib.rt) ties successful results to RattleXML's namespace resolution and descendant query specification for the supplied URI, local name and filters.
- [Index proofs](qualified/proofs/Lib.antt) relate wildcard and named element tests and individual attribute comparisons to RattleXML predicates. The [index encoder](qualified/src/lib.rt) proves that a successful write preserves the original prefix and appends the specified sequence of row ordinals, expanded names and attribute fields within the supplied capacity. Rejection implies an exceeded capacity or row limit. The decoder checks exact ordinal, URI, name and attribute slices and proves that consuming a pair shortens the input. The [search proof](qualified/specs/Lib.antt) accounts for every decoded entry and its attribute tests. On success the output contains exactly the matching four-byte ordinals in encounter order and the input is exhausted. Tests compare 117 indexed searches and 192 repeated or shadowed searches against full resolution and reject every truncation of a sample index entry.
- The [scope classifier](qualified/src/lib.rt) proves its four flags against a fold over the complete row sequence. Only elements contribute. The flags track whether names need resolution, whether descendants declare bindings or have prefixed tags, and whether any declaration exceeds 1,024 bytes. Namespace validity still relies on RattleXML resolution.
- The [attribute lookup contract](records/src/lib.rt) relates each successful offset to a sequence of complete nonmatching pairs followed by a matching key and a terminated value, or a final empty key for absence. Offset zero is reserved for absence. The native bridge checks the parent link and returns two offsets per result. Adjacent siblings can reuse a parent lookup without sharing mutable Ruby strings.
- The [location proof](qualified/proofs/Lib.antt) verifies that the packed word fits a positive CRuby immediate on the supported target and recovers the element and parent offsets. A nonzero span reconstructs both bounds of an empty element. Longer spans and nonempty elements use the original tape header. The Ruby decoder and native bridge are checked separately by differential tests.
- The [cache proof](qualified/proofs/Lib.antt) shows that substituting the current values produces the same encoded entry as full resolution when the expanded tag and ordered attribute names agree and the supplied values match the resolved row. The verified [cached encoder](qualified/src/lib.rt) reads both inputs immutably. Its loop emits each expanded name with the corresponding lexical value in order. A failed write implies an exceeded capacity or unequal attribute counts. The verified shape comparison checks tag bytes and every ordered lexical key independently of values. The verified candidate loop returns the first matching slot in the supplied descendant slice or its length on a miss. The insertion proof covers one descendant at a time. It preserves the table on a hit, adds a copy of the ordered lexical fields under the root on a miss and declines a seventeenth distinct shape. The table loop starts with a copy of the root and slot zero. On success the Table relation accounts for every input row in order, including a zero placeholder for each non-element, with exactly one ID per row. The verified shared index loop checks slot bounds, keeps the original ordinal across character rows and serializes the root separately from descendants. On success it appends the specified bytes for the complete row sequence within capacity. The caller must still establish the common scope and alignment premise.
- The [field step](records/src/lib.rt) specifies when a text or CDATA record contributes bytes, when the current field closes and which boundary carries forward. A nested step ending before the active boundary cannot close the field. On a successful range traversal, the cursor reaches the supplied limit with no open field. The output size fits both the input range and the destination buffer. The [traversal relation](records/specs/Lib.antt) connects each decoded offset and field decision to the exact slice written and optional NUL terminator. Each successful copy preserves the surrounding bytes, and a failed copy leaves its destination intact.
- The [path output step](records/src/lib.rt) relates the next cursor and descent decision to the path predicate. Only a hit advances the output cursor. It writes either a four-byte little-endian offset or an eight-byte packed record. The [Walk relation](records/specs/Lib.antt) traces both output layouts through the complete traversal on success from the document frame to an empty stack at the end of the tape. It relates tag fields and path components to the active depth, checks subtree ends on descent and unwind, and accounts for each output write. The termination measure counts twice the remaining bytes plus the stack depth. This assumes the supplied path components and does not prove equivalence to XPath semantics.
- The [sibling walk](records/specs/Lib.antt) proves that a successful traversal reaches the requested limit by following exclusive subtree ends. Every element writes one eight-byte word containing its record, child and end offsets, in order. Character records leave the buffer unchanged. The proof covers the Rattle loop and packed output. The ABI converts bytes to words and Ruby unpacks them outside the proof.
- [Ninety-four mutations](tests/proof_mutations.py) must fail at the intended proof goals. [An independent oracle](tests/axis.rb) checks 1,024 axis inputs by walking parent chains backwards. A [record test](tests/records.rb) walks 128 generated trees independently of the encoded offsets and checks 768 paths in both output layouts and 768 direct query results in document order. It checks all 127 descendant depths before a sibling and at EOF, and rejects partial records at 28 truncation points. [Mixed-content searches](tests/lookup.rb) compare 256 more ordered results against the native gem.
- [Differential tests](tests/check.rb) compare actual outputs against the native gem, including [256 generated inputs](tests/generated.rb). Additional tests exercise rejected requests, concurrent independent documents, maximum depth, a 1 MiB input and a 10,000-node selection.
- Coverage gates apply to Ruby adapter code under `lib/` at 100% line and 100% branch coverage. Use `SHOW_MISSES=1 ruby tests/check.rb` to inspect uncovered lines and branches.

The functional proofs cover specific Rattle kernels. The native bridge uses the
Rattle Rust dialect. The optimized joined shared object, CRuby, Fiddle,
correspondence between
all emitted bytes and XML text semantics, ordering edited offsets, transferring
results to Ruby, Ruby object identity, cache invalidation, selector parsing,
HTML recovery and sanitization policy lie outside those proofs. There is no end-to-end correctness or security claim.

Verification also gates the time and Ruby allocations of nine workloads, then
runs separate Linux processes for small and large cases to check RSS growth, peak RSS and retained objects.
Run `ruby bench/compare.rb` after the build. See [measurements and methodology](bench/README.md).

## License

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). The installed gems
and submodule retain their respective licenses.
