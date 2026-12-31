# End-to-end samples include parsing, selection, and application work.
require "open3"
require "json"
require "rbconfig"

if ARGV.first == "worker"
  require_relative "../lib/rattle_nokogiri" if ARGV.last == "rattle"
  require_relative "../tests/workloads"
  abort "unexpected backend" unless Nokogiri.uses_libxml? == (ARGV.last == "original")
  results = Workloads::CASES.to_h do |kind|
    input = Workloads.public_send(kind)
    control = Workloads.process(kind, input)
    samples = Array.new(5) do
      GC.start
      before = GC.stat(:total_allocated_objects)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = Workloads.process(kind, input)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      count = GC.stat(:total_allocated_objects) - before
      abort "unstable output for #{kind}" unless result == control
      [1000 * elapsed, count]
    end
    [kind, [input.bytesize, samples.sort[2], control]]
  end
  puts JSON.generate(results)
  exit
end

budgets = {"catalog" => 30_000, "catalog_batch" => 18_000, "feed" => 3_800, "feed_batch" => 2_200, "feed_edges" => 120, "headlines" => 700,
           "joined_headlines" => 60, "headline_count" => 40, "headline_edges" => 60, "item_rows" => 1_600, "drawing_links" => 440, "drawing_probe" => 1_100, "drawing" => 1_250, "drawing_batch" => 560, "drawing_edges" => 165, "drawing_labels" => 530, "article" => 36_600}
runs = %w[original rattle].map do |backend|
  out, err, status = Open3.capture3(RbConfig.ruby, __FILE__, "worker", backend)
  abort err unless status.success?
  JSON.parse(out)
end
puts "Synthetic workloads, median ms and Ruby objects (Nokogiri / Rattle)"
runs.first.each do |kind, (bytes, (original, objects), control)|
  size, (current, allocations), result = runs.last.fetch(kind)
  abort "workload mismatch for #{kind}" unless bytes == size && control == result
  abort "allocation regression for #{kind}: #{allocations}" if allocations > budgets.fetch(kind)
  printf "%-10s %7d bytes %8.2f / %8.2f ms %6.2fx %d / %d objects\n",
         kind, bytes, original, current, current / original, objects, allocations
end
