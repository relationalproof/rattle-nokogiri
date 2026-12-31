# Comparing the two CRuby backends

Run `ruby bench/compare.rb --check` after building the shared object.
The driver starts separate processes for each backend, alternates their order
and checks outputs. It takes the median of seven batches in each process, then
the median of five processes per backend. GC runs before each batch. Timings
exclude process startup and gem loading. The allocation columns count Ruby
objects only. Run without `--check` to measure without enforcing the budgets.

## Local measurements

One verification run on Linux x86-64 used an AMD Ryzen AI Max+ 395, CRuby
3.4.13, Nokogiri 1.19.7 and the pinned Rattle preview compiler. Times are
microseconds per operation. The ratio divides Rattle time by upstream time.
The final column shows the regression ceilings for this fixture. These are
deliberately wider than local observations to tolerate runner variability.

| Workload | Nokogiri | Rattle | Time ratio | Ruby objects, upstream / Rattle | Max ratio / objects |
| --- | ---: | ---: | ---: | ---: | ---: |
| XML parse and root name | 74.61 | 36.12 | 0.48 | 8 / 20 | 2.0 / 30 |
| XML parse and visit all items | 179.65 | 244.93 | 1.36 | 810 / 823 | 2.5 / 950 |
| Repeated element children | 1.76 | 0.22 | 0.12 | 1 / 1 | 1.0 / 8 |
| HTML4 fragment and text | 10.87 | 9.50 | 0.87 | 36 / 57 | 2.0 / 90 |
| Rails safe list | 68.78 | 70.92 | 1.03 | 265 / 324 | 2.0 / 420 |
| Parse and first XPath | 142.11 | 47.94 | 0.34 | 23 / 76 | 2.0 / 95 |
| Varying XPath | 67.98 | 9.05 | 0.13 | 15 / 59 | 1.5 / 75 |
| Repeated XPath | 60.82 | 2.52 | 0.04 | 15 / 22 | 0.5 / 35 |
| Repeated CSS | 73.06 | 3.75 | 0.05 | 20 / 28 | 0.5 / 35 |

The repeated children workload reads the element count of one unchanged
root with 200 elements interleaved with 200 text nodes. The first call
caches the count before timing begins. The other XML workloads use
200 sibling items. Both parsers validate the full
input. Reading just the root leaves most Ruby wrappers unallocated. The
second workload also reads every item's ID and text. The previous version
(`9540e5f`) allocated 2,435 Ruby objects for a full visit and 529 for Rails
sanitization. First-child offsets add four native bytes per element. The
Ruby allocation count excludes those bytes and all native heap usage.

The first-query case parses a fresh document for every lookup. The last three
cases retain one document. Varying XPath scans the compact records for changing
values, while repeated XPath and CSS can reuse cached selections. The HTML
fixture is a short paragraph. Full traversal and Rails sanitization still take
longer here, and only repeated element children matches the upstream Ruby allocation count.
Results vary with hardware, CPU load, document shape and mutation frequency.

## Sustained load

Run `SOAK_SECONDS=120 ruby bench/soak.rb` to repeat XML parsing, selection,
edits and HTML sanitization. A fresh process warms up for 500 iterations.
After warmup the default test runs for at least 15 seconds and 1,000 iterations.
CI runs for at least 60 seconds. The Linux process fails if peak RSS exceeds
256 MiB, post-GC RSS grows by more than 32 MiB, or more than 5,000 additional
Ruby heap slots remain live after a full collection.

An earlier local 120-second run completed 425,550 iterations. RSS after full collections
went from 20,380 to 20,580 KiB, peak RSS was 20,580 KiB, and live slots went
from 34,198 to 34,064. This short run does not establish long-term leak freedom
or predict memory use on larger workloads.

Run `SOAK_SECONDS=300 ruby bench/soak.rb large` for all seventeen application
cases below. Each cycle reparses each input and compares all outputs with
the warmup results. Three warmup cycles precede the first memory reading.
The same memory ceilings apply. CI runs each mode in a fresh process for
at least 60 seconds and the large mode completes at least ten cycles.

## Application workloads

Run `ruby bench/workloads.rb` for seventeen cases on seven generated documents. The runner
compares complete results from separate processes and reports the median
of five runs per backend after warmup. GC runs before each sample. Input
generation is excluded. CI requires matching output and checks Ruby allocation budgets. It reports
times without a speed threshold for these larger workloads.

| Input | Included operations |
| --- | --- |
| 6,000-product catalog | Select a class, unlink one product, requery and read the original snapshot |
| Same catalog, batched | Use `attribute_text_rows("sku")` on the original selection after the unlink |
| 500-item RSS feed | Follow a child path and read titles, GUIDs and CDATA descriptions |
| Same feed, batched | Read the same fields with the adapter extension and compare to ordinary Nokogiri iteration |
| Same feed, indexed | Count items and read the first and last item text |
| 600 XML headlines | Map text over root elements with nested tags, empty fields, comments and interleaved text |
| Same headlines, joined | Concatenate element text while excluding interleaved text and comments |
| Same headlines, count | Count direct elements without materializing all wrappers |
| Same headlines, indexed | Read the first, penultimate and last element text |
| 500 direct XML children | Read IDs and descendant text across inline elements and comments |
| SVG links | Read XLink values without requesting any ancestors |
| SVG namespace probe | Look up the wrong URI before reading the correct XLink attribute |
| 128-group SVG document | Resolve namespaces, select use elements and read XLink attributes |
| Same SVG, batched | Pair parent IDs and XLink values with `parent_attribute_rows` |
| Same SVG, indexed | Check the count and read parent IDs and XLink values at both ends |
| SVG labels | Read empty, UTF-8 and nested text via an ordinary XPath and `map(&:text)` |
| 120-paragraph HTML article | Run Rails HTML4 safe-list sanitization with tag and attribute restrictions |

These synthetic examples include costs that the small benchmarks omit.
A catalog deletion materializes the affected sibling list. The SVG case
builds the expanded-name index for a single query. The ordinary feed case reads
individual fields, including CDATA leaves, so it does not measure the
NodeSet text batching path. All batch cases include parsing and
selection and check every field against ordinary Nokogiri iteration. The
8,000-product catalog exceeds the combined node and attribute budget even
though its input fits in 1 MiB. The limits suite checks its rejection.


| Ruby objects per operation | Before (`968a838`) | Local measurement | CI maximum |
| --- | ---: | ---: | ---: |
| Catalog | 24,154 | 18,154 | 21,000 |
| Batched catalog | 15,166 | 15,166 | 18,000 |
| Feed | 5,079 | 3,584 | 3,800 |
| Batched feed | 3,589 | 2,086 | 2,200 |
| Indexed feed | — | 84 | 120 |
| Headlines | — | 629 | 700 |
| Joined headlines | — | 35 | 60 |
| Headline count | — | 24 | 40 |
| Indexed headlines | — | 34 | 60 |
| Direct child rows | — | 1,540 | 1,600 |
| SVG links | — | 390 | 440 |
| SVG namespace probe | — | 905 | 1,100 |
| Drawing | 2,163 | 1,161 | 1,250 |
| Batched drawing | — | 511 | 540 |
| Indexed drawing | — | 151 | 165 |
| SVG labels | — | 483 | 530 |
| Article | 43,256 | 36,417 | 36,600 |

These counts exclude native allocations. The baseline comes from the
[previous CI run](https://github.com/relationalproof/rattle-nokogiri/actions/runs/51533615576).

## Locating the cost of a query

Run `ruby bench/stages.rb` for native HTML parsing and cumulative SVG and RSS costs on the Rattle
adapter. Each SVG or RSS stage starts from the same frozen input and parses a fresh
document. The HTML controls measure an article and its uppercase variant before decoration. The SVG measurements separate tape creation, wrapping hits, visiting parents, reading parent IDs and resolving XLink values.
The selection stages include parsing. The full cases also read fields.
The mixed-subtree stage times repeated reads of a pre-parsed root with 256 groups of text, comments, elements and CDATA.
The wide sibling stage parses 2,000 groups of mixed content and checks the number of direct elements on every iteration.
The script reports the median of seven batches of 100 operations and the
Ruby object count in that batch. Independent samples can fluctuate, so the
stage differences are estimates. The end-to-end comparison above checks
results against the gem.

## Rails decoration

Run `ruby bench/decorators.rb` in a separate process to count calls to
`Document#decorate` and Ruby allocations during each call, grouped by
receiver node class. The instrumented sanitizer must produce the same
output as an uninstrumented run. One local article run recorded 2,882
calls and 7,325 allocations inside them, including 1,321 calls for
NodeSets. These counters include Ruby dispatch overhead. The benchmark
does not change the scrubber policy or skip decorators.

## Wrapper storage

Run `ruby bench/wrappers.rb` on CRuby to measure shallow wrapper sizes after
two warmup runs. On Ruby 3.4.13, 500 RSS items and 1,500 field elements used
160,000 bytes combined, down from 320,000 at `b37f7a3`. The 120 decorated
paragraphs used 9,600 bytes, down from 19,200. These numbers exclude
referenced objects, native buffers and allocator overhead. They depend on
the Ruby version and allocation history.

The same script counts allocations while parsing and scrubbing 300 empty
HTML elements. Sharing empty child arrays reduced that count from 10,243
to 9,943 on this fixture. Each public NodeSet remains independently mutable.

The script also measures two isolated operations. Compared with `54a95a6`,
1,000 slices of 80 decorated nodes used 5,000 allocations instead of 17,000.
Checking four attribute keys 10,000 times on an existing XML element used
zero allocations after warmup, down from 30,000. Three keys were present,
including an empty value and a long UTF-8 string. These results exclude parsing.

The decorated slice edit case appends a new member followed by an existing
one to each 80-node slice. On CRuby 3.4.13, 1,000 iterations used 8,000
allocations, down from 88,000 at `24e26cc`. The order and uniqueness checks
also run against Nokogiri in `tests/rails.rb`.

## Comparing revisions

Run `ruby bench/revisions.rb /path/to/built/base` from the candidate checkout
with both native backends built. The runner loads each revision's Ruby adapter
and backend in a fresh process using the candidate's workload definitions.
Use the same Ruby and gems on an otherwise idle host. For example, on Linux
prefix the command with `taskset -c 8` if CPU 8 is available.

Twenty pairs alternate which version runs first. Every sample must match
the initial input size and complete output. A case fails if the median
candidate/base time ratio exceeds 1.10 and its lower quartile exceeds 1.05.
This local comparison needs two builds. Single-checkout CI tests the decision
logic, compares against Nokogiri and enforces the allocation budgets above.
