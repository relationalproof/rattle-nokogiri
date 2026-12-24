# Use separate processes for mutually exclusive extension loaders.
require "json"
require "open3"
require "rbconfig"

unless ARGV.first == "worker"
  abort "usage: ruby bench/compare.rb [--check]" unless [[], ["--check"]].include?(ARGV)
  # These are regression ceilings on the fixed fixtures, not speed targets.
  # Columns are time relative to upstream and Ruby objects per operation.
  limits = {
    "XML parse" => [2.0, 30],
    "parse + visit all" => [2.5, 950],
    "repeated children" => [1.0, 8],
    "HTML4 fragment" => [2.0, 90],
    "Rails safe list" => [2.0, 420],
    "parse + first XPath" => [2.0, 95],
    "varying XPath" => [1.5, 75],
    "repeated XPath" => [0.5, 35],
    "repeated CSS" => [0.5, 35]
  }
  failures = []
  order = %w[original rattle]
  results = {"original" => [], "rattle" => []}
  5.times do
    order.each do |backend|
      args = [RbConfig.ruby, __FILE__, "worker", backend]
      out, err, status = Open3.capture3(*args)
      abort err unless status.success?
      results.fetch(backend) << JSON.parse(out)
    end
    order.reverse!
  end
  puts "Median microseconds/op (#{RUBY_DESCRIPTION})"
  printf "%-23s %11s %11s %10s %12s\n", "workload", "Nokogiri", "Rattle", "time ratio", "allocs N/R"
  results["original"].first.each do |key, (_, _, control)|
    medians = results.values.map do |runs|
      samples = runs.map { |r| r.fetch(key) }
      abort "result mismatch for #{key}" unless samples.all? { |s| s.last == control }
      samples.sort_by(&:first)[2]
    end
    original, allocs = medians.first
    candidate, other = medians.last
    printf "%-23s %11.2f %11.2f %9.2fx %12s\n", key, original, candidate, candidate / original, "#{allocs}/#{other}"
    if ARGV.include?("--check")
      max_time, max_allocs = limits.delete(key)
      abort "missing budget for #{key}" unless max_time
      failures << "#{key} time exceeded #{max_time}x" if candidate > max_time * original
      failures << "#{key} allocations exceeded #{max_allocs}" if other > max_allocs
    end
  end
  abort "missing benchmarks: #{limits.keys}" if ARGV.include?("--check") && !limits.empty?
  abort failures.join("\n") unless failures.empty?
  exit
end

require_relative "../lib/rattle_nokogiri" if ARGV.last == "rattle"
require "nokogiri"
require "rails-html-sanitizer"
abort "unexpected backend" unless !!Nokogiri.uses_libxml? == (ARGV.last == "original")
xml = "<r>" + 200.times.map { |i| "<item id='#{i}' class='#{i.even? ? "even" : "odd"}'>#{i}</item>" }.join + "</r>"
fragment = "<p>Hello <b>world</b> &amp; <i>friends</i></p>"
doc = Nokogiri.XML(xml)
mixed = Nokogiri.XML("<r>" + "<i/>text" * 200 + "</r>").root
cleaner = Rails::HTML4::SafeListSanitizer.new
jobs = {
  "XML parse" => [15, ->(_) { Nokogiri.XML(xml).root.name }],
  "parse + visit all" => [15, lambda { |_|
    Nokogiri.XML(xml).root.element_children.sum { |n| n["id"].to_i + n.text.to_i }
  }],
  "repeated children" => [300, ->(_) { mixed.element_children.length }],
  "HTML4 fragment" => [100, ->(_) { Nokogiri::HTML4.fragment(fragment).text }],
  "Rails safe list" => [50, ->(_) { cleaner.sanitize(fragment, tags: %w[p b]) }],
  "parse + first XPath" => [15, ->(_) { Nokogiri.XML(xml).at_xpath("//item[@id='199']").text }],
  "varying XPath" => [150, ->(i) { doc.at_xpath("//item[@id='#{i}']").text }],
  "repeated XPath" => [300, ->(_) { doc.at_xpath("//item[@id='199']").text }],
  "repeated CSS" => [150, ->(_) { doc.css("item.even").length }]
}
results = {}
jobs.each do |name, (n, job)|
  controls = n.times.map(&job)
  samples = 7.times.map do
    GC.start
    objects = GC.stat(:total_allocated_objects)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    n.times(&job)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    [elapsed * 1e6 / n, (GC.stat(:total_allocated_objects) - objects) / n]
  end
  results[name] = [*samples.sort[3], controls]
end
puts JSON.generate(results)
