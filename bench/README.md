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
| XML parse and root name | 80.51 | 39.87 | 0.50 | 8 / 21 | 2.0 / 30 |
| XML parse and visit all items | 209.72 | 265.73 | 1.27 | 810 / 827 | 2.5 / 950 |
| HTML4 fragment and text | 13.11 | 10.16 | 0.78 | 36 / 68 | 2.0 / 90 |
| Rails safe list | 83.31 | 96.61 | 1.16 | 265 / 343 | 2.0 / 420 |
| Parse and first XPath | 166.12 | 63.49 | 0.38 | 23 / 78 | 2.0 / 95 |
| Varying XPath | 68.96 | 10.66 | 0.15 | 15 / 60 | 1.5 / 75 |
| Repeated XPath | 63.09 | 2.80 | 0.04 | 15 / 23 | 0.5 / 35 |
| Repeated CSS | 82.22 | 4.51 | 0.05 | 20 / 29 | 0.5 / 35 |

All XML workloads use 200 sibling items. Both parsers validate the full
input. Reading just the root leaves most Ruby wrappers unallocated. The
second workload also reads every item's ID and text. The previous version
(`9540e5f`) allocated 2,435 Ruby objects for a full visit and 529 for Rails
sanitization. First-child offsets add four native bytes per element. The
Ruby allocation count excludes those bytes and all native heap usage.

The first-query case parses a fresh document for every lookup. The last three
cases retain one document. Varying XPath scans the compact records for changing
values, while repeated XPath and CSS can reuse cached selections. The HTML
fixture is a short paragraph. Full traversal and Rails sanitization still take
longer here, and all eight workloads allocate more Ruby objects than upstream.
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
