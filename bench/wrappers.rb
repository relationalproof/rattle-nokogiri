# Measure shallow CRuby wrapper bytes, excluding referenced strings, arrays
# and native buffers. Warm each allocation site before sampling.
require_relative "../lib/rattle_nokogiri"
require_relative "../tests/workloads"
require "objspace"

def wrapper_sizes
  items = Nokogiri.XML(Workloads.feed).xpath("/rss/channel/item")
  fields = items.flat_map { |item| item.element_children.to_a }
  raise unless items.size == 500 && fields.size == 1500 && fields.last.text.include?("499")
  article = Loofah.html4_fragment(Workloads.article)
  paragraphs = article.children.to_a
  raise unless paragraphs.size == 120
  [items, fields, paragraphs].map { |nodes| nodes.sum { |node| ObjectSpace.memsize_of(node) } }
end

2.times { wrapper_sizes }
puts "Shallow bytes for 500 items, 1500 fields, 120 decorated paragraphs"
puts wrapper_sizes.join(" / ")

def empty_element_allocations(html)
  GC.start
  before = GC.stat(:total_allocated_objects)
  fragment = Loofah.html4_fragment(html)
  fragment.scrub!(:strip)
  count = GC.stat(:total_allocated_objects) - before
  raise unless fragment.children.size == 100
  count
end

html = "<p><br><img><i></i></p>" * 100
2.times { empty_element_allocations(html) }
puts "Allocations to parse and scrub 300 empty elements: #{empty_element_allocations(html)}"
