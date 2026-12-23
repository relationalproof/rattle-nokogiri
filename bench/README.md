# Comparing the two CRuby backends

Run `ruby bench/compare.rb` after `./verify.sh`. The driver uses fresh processes
for each backend, alternates their order and checks the results before reporting
times. It takes the median of seven batches in each process, then the median of
five processes per backend. GC runs before each batch. Timings exclude process
startup and gem loading. The allocation columns count Ruby objects only.

One local run used `taskset -c 8 ruby bench/compare.rb` on an AMD Ryzen AI Max+
395, Linux x86-64, CRuby 3.4.13 and Nokogiri 1.19.7. Times are microseconds
per operation. Smaller numbers are better. Ratios divide Rattle time by
upstream time.

| Workload | Nokogiri | Rattle | Time ratio | Ruby objects, upstream / Rattle |
| --- | ---: | ---: | ---: | ---: |
| XML parse | 157.29 | 841.79 | 5.35 | 8 / 4435 |
| HTML4 fragment and text | 24.25 | 21.14 | 0.87 | 36 / 121 |
| Rails safe list | 151.66 | 168.51 | 1.11 | 265 / 521 |
| Parse and first XPath | 261.15 | 1246.50 | 4.77 | 23 / 5751 |
| Varying XPath | 101.00 | 59.83 | 0.59 | 15 / 218 |
| Repeated XPath | 94.84 | 5.21 | 0.05 | 15 / 31 |
| Repeated CSS | 120.90 | 7.91 | 0.07 | 20 / 33 |

The XML workload has 200 sibling items. The last three cases retain one
document across calls. Varying XPath reuses the attribute index and changes
the lookup value. Repeated XPath and CSS can reuse cached selections. The
first-query case parses a fresh document for every lookup and includes index
construction. The HTML fixture is one short paragraph.

The largest remaining costs here are XML materialization and the first query.
The Rattle backend allocated more Ruby objects on every workload. Timings
vary with CPU contention, and small differences on the HTML and Rails fixtures
should be rechecked on the target machine. This suite does not measure peak RSS,
tail latency or long-running Rails workloads.
