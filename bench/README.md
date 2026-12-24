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
| XML parse and root name | 77.95 | 39.60 | 0.51 | 8 / 28 | 2.0 / 60 |
| XML parse and visit all items | 194.95 | 473.10 | 2.43 | 810 / 2435 | 4.5 / 3200 |
| HTML4 fragment and text | 12.76 | 11.73 | 0.92 | 36 / 121 | 2.5 / 180 |
| Rails safe list | 77.80 | 112.38 | 1.44 | 265 / 529 | 3.0 / 750 |
| Parse and first XPath | 157.43 | 62.17 | 0.39 | 23 / 99 | 2.0 / 160 |
| Varying XPath | 70.50 | 14.41 | 0.20 | 15 / 67 | 1.5 / 100 |
| Repeated XPath | 65.14 | 3.15 | 0.05 | 15 / 28 | 0.5 / 60 |
| Repeated CSS | 83.03 | 4.41 | 0.05 | 20 / 33 | 0.5 / 60 |

All XML workloads use 200 sibling items. Both parsers validate the full
input. Reading just the root leaves most Ruby wrappers unallocated. The
second workload also reads every item's ID and text. Before lazy wrapping,
the Rattle backend allocated 4,435 Ruby objects for a root read, 5,841 for
a full visit and about 5,750 for parsing with one XPath lookup.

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

A local 120-second run completed 425,550 iterations. RSS after full collections
went from 20,380 to 20,580 KiB, peak RSS was 20,580 KiB, and live slots went
from 34,198 to 34,064. This short run does not establish long-term leak freedom
or predict memory use on larger workloads.
