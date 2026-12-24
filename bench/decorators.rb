# Isolate instrumentation from the timing benchmarks. Measure decoration
# calls and Ruby allocations inside them on the large Rails article.
require_relative "../lib/rattle_nokogiri"
require_relative "../tests/workloads"

module DecorationCounts
  COUNTS = Hash.new { |hash, klass| hash[klass] = [0, 0] }

  def decorate(node)
    counts = COUNTS[node.class]
    before = GC.stat(:total_allocated_objects)
    result = super
    counts[1] += GC.stat(:total_allocated_objects) - before
    counts[0] += 1
    result
  end
end

article = Workloads.article
expected = Workloads.process(:article, article)
Nokogiri::XML::Document.prepend(DecorationCounts)
2.times do
  raise unless Workloads.process(:article, article) == expected
  DecorationCounts::COUNTS.each_value { |counts| counts.fill(0) }
end
GC.start
before = GC.stat(:total_allocated_objects)
raise unless Workloads.process(:article, article) == expected
puts "Total article allocations: #{GC.stat(:total_allocated_objects) - before}"
DecorationCounts::COUNTS.each do |klass, (calls, objects)|
  puts "#{klass}  #{calls} calls  #{objects} objects"
end
