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

def slice_allocations(nodes)
  GC.start
  before = GC.stat(:total_allocated_objects)
  1000.times { raise unless nodes[1, 80].length == 80 }
  GC.stat(:total_allocated_objects) - before
end

nodes = Loofah.html4_fragment("<div>#{"<i>item</i>" * 100}</div>").children.first.children
slice_allocations(nodes)
puts "Allocations for 1,000 decorated slices of 80 nodes: #{slice_allocations(nodes)}"

def presence_allocations(node, keys)
  GC.start
  before = GC.stat(:total_allocated_objects)
  10_000.times { keys.each { |key| node.key?(key) } }
  GC.stat(:total_allocated_objects) - before
end

node = Nokogiri.XML("<r id='a' name='' data='#{'茶' * 512}'/>").root
keys = %w[id name data missing]
presence_allocations(node, keys)
puts "Allocations for 40,000 attribute presence checks: #{presence_allocations(node, keys)}"

def slice_edit_allocations(nodes)
  GC.start
  before = GC.stat(:total_allocated_objects)
  1000.times do
    slice = nodes[1, 80]
    slice << nodes[0] << nodes[2]
    raise unless slice.length == 81
  end
  GC.stat(:total_allocated_objects) - before
end

slice_edit_allocations(nodes)
puts "Allocations for 1,000 decorated slices with distinct and duplicate appends: #{slice_edit_allocations(nodes)}"
