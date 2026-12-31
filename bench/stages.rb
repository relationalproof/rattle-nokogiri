# Cumulative costs on a fresh document. Time each stage independently
# so the wrappers created by a previous sample cannot be reused.
require_relative "../lib/rattle_nokogiri"
require_relative "../tests/workloads"
require "benchmark"

def measure(label, &operation)
  operation.call
  samples = Array.new(7) do
    GC.start
    before = GC.stat(:total_allocated_objects)
    seconds = Benchmark.realtime { 100.times(&operation) }
    [seconds * 10_000, (GC.stat(:total_allocated_objects) - before) / 100]
  end
  printf "%-25s %9.2f us %6d objects\n", label, *samples.sort[3]
end

article = Workloads.article.freeze
upper = article.upcase.freeze
measure("HTML native lowercase") { RattleNokogiri::Native.tape(article) }
measure("HTML native uppercase") { RattleNokogiri::Native.tape(upper) }

svg = Workloads.drawing.freeze
ns = {"s" => "http://www.w3.org/2000/svg", "x" => "http://www.w3.org/1999/xlink"}
measure("SVG native tape") { RattleNokogiri::Native.tape(svg, document: true) }
measure("SVG parse") { Nokogiri.XML(svg) }
measure("SVG parse and select") { Nokogiri.XML(svg).xpath("//s:use[@x:href]", ns) }
measure("SVG wrap hits") { Nokogiri.XML(svg).xpath("//s:use[@x:href]", ns).to_a }
measure("SVG with parents") { Nokogiri.XML(svg).xpath("//s:use[@x:href]", ns).map(&:parent) }
measure("SVG parent IDs") { Nokogiri.XML(svg).xpath("//s:use[@x:href]", ns).map { |n| n.parent["id"] } }
measure("SVG XLink values") do
  Nokogiri.XML(svg).xpath("//s:use[@x:href]", ns).map { |n| n.attribute_with_ns("href", ns["x"]).value }
end
measure("SVG full") { Workloads.process(:drawing, svg) }

feed = Workloads.feed.freeze
measure("RSS parse") { Nokogiri.XML(feed) }
measure("RSS parse and select") { Nokogiri.XML(feed).xpath("/rss/channel/item") }
measure("RSS full") { Workloads.process(:feed, feed) }
measure("RSS batched") { Workloads.process(:feed_batch, feed) }

mixed = Nokogiri.XML("<r>#{"<p>茶<!--skip--><b>!</b><![CDATA[&]]></p>" * 256}</r>").root
raise unless mixed.text == "茶!&" * 256
measure("Mixed subtree text") { mixed.text }

wide = "<r>#{"text<a/><!--x--><![CDATA[y]]>" * 2000}</r>".freeze
measure("Wide mixed parse + children") { raise unless Nokogiri.XML(wide).root.element_children.size == 2000 }
