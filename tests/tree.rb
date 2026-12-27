require "nokogiri"
doc = Nokogiri::XML::Document.new
puts doc.root.nil?
puts doc.type
root = Nokogiri::XML::Node.new("notes", doc)
doc.root = root
puts doc.root.equal?(root)
puts root.parent.equal?(doc)
puts root.class.name
puts root.element?
puts root.line
a = doc.create_element("note", "A & B", id: 7)
b = doc.create_element("after")
c = doc.create_element("middle")
root.add_child(a)
puts a.document.equal?(doc)
puts a.name
puts a[:id]
puts a.has_attribute?("id")
puts a.text
puts a.children.first.text?
puts a.children.first.content
puts a.elements.empty?
puts root.element_children.first.equal?(a)
puts root.content
root << b
snapshot = root.children
a.add_next_sibling(c)
puts a.next.equal?(c)
puts b.previous.equal?(c)
puts c.next_sibling.equal?(b)
puts snapshot.length
puts root.elements.length
puts root.children.last.node_name
puts (snapshot | root.elements).length
puts c.unlink.equal?(c)
puts c.parent.nil?
puts c.next.nil?
puts b.previous.equal?(a)
b.add_previous_sibling(c)
puts c.previous_sibling.equal?(a)
c.name = "title"
c.content = " <b>"
puts root.inner_text
puts root.children[1].name
b.add_child(c)
puts root.elements.size
puts c.parent.equal?(b)
puts b.text
puts b.children.first.equal?(c)
a["id"] = "8"
puts a.attribute_nodes.length
puts a.delete("id").value
puts a["id"].nil?
ns = a.add_namespace("p", "urn:test")
puts ns.prefix
puts ns.href
puts ns.document.equal?(doc)
puts a.namespace.nil?
a.namespace = ns
puts a.namespace.href
puts a.namespace_definitions.length
puts doc.errors.empty?
puts root.previous.nil?
puts root.next.nil?
puts root.elements[0, 1].first.equal?(a)
puts root.elements[-1].equal?(b)
puts root.elements[2].nil?
puts root.elements[3, 1].nil?
temp = doc.create_element("temp")
temp.content = "&amp; <tag> \"Q\""
puts temp.content
puts temp.encode_special_chars(temp.content)
temp.content = ""
puts temp.children.length
temp.add_namespace_definition(nil, "urn:temp")
puts temp.namespace.href
temp["id"] = "123"
puts temp.remove_attribute("id").parent.nil?
puts temp.attribute_nodes.empty?
root.add_child(temp)
puts root.children.length
puts root.children.unlink.length
puts root.children.empty?
puts temp.parent.nil?
doc.root = nil
puts doc.root.nil?
puts root.parent.nil?
doc = Nokogiri.XML("<r><a/><b/><c/></r>")
items = doc.root.children
puts items[0..1].map(&:name).inspect
puts items[-2, 2].map(&:name).inspect
puts items[9, 1].nil?
empty = items.first.children
empty << items.last
puts empty.length
puts items.first.children.length
puts items[1].children.length

tree = Nokogiri.XML("<r><a/><b/><c/></r>")
set = tree.root.element_children
seen = []
enum = set.each
puts enum.class
puts enum.each { |n| seen << n.name; set << tree.root }.equal?(set)
puts [seen, set.map(&:name)].inspect

note = Nokogiri::XML::Comment.new(tree, "茶")
tree.root.add_child(note)
puts [note.comment?, note.content, note.parent.equal?(tree.root)].inspect

snapshot = tree.root.element_children
puts snapshot.map.class
puts snapshot.map { |node| snapshot << tree.root; node.name }.inspect
puts snapshot.map(&:name).inspect
puts tree.root.element_children.map(&:name).inspect

entry = Nokogiri.XML("<entry first='文字' empty='' last='A&amp;B'/>").root
puts entry.attribute_nodes.map { |a| [a.name, a.value, a.value.encoding.name] }.inspect
entry["first"].clear
puts [entry["first"], entry["last"]].inspect

created = Nokogiri::XML::Node.new("item", tree) { |n| n["k"] = "v" }
text = Nokogiri::XML::Text.new("old", tree) { |n| n.content = "new" }
created.add_child(text)
puts [created["k"], created.content, text.parent.equal?(created)].inspect

cleared = Nokogiri.XML("<r xmlns=''><a/></r>")
puts [cleared.root.namespace&.href, cleared.root.element_children.first.namespace&.href].inspect

# Check both sides of the short text interval, including wraparound and
# a later record whose end has the same low byte as the first text end.
[0, 1, 9, 10, 245, 246, 247, 501].each do |size|
  value = "a" * size
  doc = Nokogiri.XML("<r pad='#{'x' * 220}'><a>#{value}</a><b><![CDATA[#{value}]]></b></r>")
  puts doc.root.element_children.map { |child| [child.text.bytesize, child.text == value] }.inspect
end
[245, 246, 247].each do |size|
  root = Nokogiri.XML("<r>字<!--#{'x' * size}--></r>").root
  puts [root.text, root.children.size].inspect
end

doc = Nokogiri.XML("<r/>")
puts [doc.node_name, doc.name].inspect
link = Nokogiri::HTML4.fragment("<a title='tea'>text</a>").children.first
puts link.attribute_with_ns("title", nil).value

doc = Nokogiri.XML("<r><i>1</i><i>2</i><i>3</i></r>")
items = doc.root.element_children
puts items.sum(10) { |n| items << doc.root; n.text.to_i }
puts [items.length, items.sum { |n| n.text.to_i }, doc.xpath("//missing").sum(7)].inspect
puts doc.root.element_children.sum(+"") { |n| n.text }.inspect
puts doc.root.children.sum { |n| break n.text if n.text == "2"; 0 }.inspect

# A deferred element snapshot still observes node edits, but its membership
# must not follow a removal, an append, or a move made before the first read.
doc = Nokogiri.XML("<r><item>skip<a>A</a><!--gap--><b>B</b><c/></item><out/></r>")
item = doc.at_xpath("//item")
before = item.element_children
puts before.map(&:text).inspect
first = doc.at_xpath("//a")
first.content = "edited"
doc.at_xpath("//out").add_child(first)
item.add_child(Nokogiri::XML::Node.new("d", doc))
puts [before.map(&:text), before.first.equal?(first), item.element_children.map(&:name)].inspect
factory = -> { Nokogiri.XML("<r><item><a>A</a><b>B</b></item></r>").at_xpath("//item") }
puts factory.call.element_children.map { |node| node.name }.inspect
puts factory.call.element_children.freeze.to_a.map(&:text).inspect
puts factory.call.element_children.each.map(&:text).inspect
puts factory.call.element_children.to_a.map(&:name).inspect
item = factory.call
set = item.element_children
set << item
puts set.map(&:name).inspect
item = factory.call
puts (item.element_children | item.children).map(&:name).inspect
puts [factory.call.element_children.length, factory.call.children.freeze.length].inspect

# The original wrapper follows the move. A saved NodeSet still points
# at the old detached text, even after a second move and content edits.
doc = Nokogiri.XML("<r><a>茶</a><b/><c/><d/></r>")
a, b, c, d = doc.root.element_children.to_a
old = a.children.freeze
copy = a.children
text = old.first
initial = Nokogiri::XML::NodeSet.new(doc, [text])
union = old | initial
b.add_child(text)
text.content = "new"
middle = b.children
slice = middle[0, 1]
c.add_child(text)
text.content = "third"
recent = c.children
d.add_child(text)
text.content = "last"
[old, copy, initial, union, middle, slice, recent, d.children].each do |set|
  puts [set.map(&:text), set.to_a.first.parent&.name, set.sum { |n| n.text.bytesize }].inspect
end
puts [old.first.equal?(text), old.first.equal?(copy.first), text.parent.name].inspect
copy << text
puts copy.map(&:text).inspect

# Appending adjacent ordinary text coalesces the destination. Existing
# references, prior snapshots and later moves have different lifetimes.
[:source, :destination].each do |which|
  doc = Nokogiri.XML("<r><a>茶</a><b><i/>B</b><c/><d/><e>!</e></r>")
  a, b, c, d, e = doc.root.element_children.to_a
  before = a.children
  incoming = before.first
  tail = b.children.last
  result = b.add_child(incoming)
  puts [result.equal?(incoming), tail == incoming, incoming.parent.name,
        b.children.length, incoming.previous_sibling.name, tail.text, before.text].inspect
  incoming.content = "x&字"
  puts [incoming.to_str, incoming.inner_text, tail.text, b.text, before.first.parent].inspect
  c.add_child(which == :source ? incoming : tail)
  puts [b.text, c.text, tail.parent&.name, incoming.parent&.name, tail == incoming].inspect
  incoming.content = "next"
  puts [tail.text, c.text, incoming.content].inspect
  d.add_child(incoming)
  puts [d.text, incoming.parent.name, incoming.text, incoming == d.children.first].inspect
  e.add_child(incoming)
  incoming.remove
  puts [incoming.parent, e.text, incoming.text].inspect
end

doc = Nokogiri.XML("<r><a>A</a><b>B</b></r>")
a, b = doc.root.element_children.to_a
source = a.children.first
b.add_child(source)
source.add_previous_sibling(Nokogiri::XML::Node.new("first", doc))
source.add_next_sibling(Nokogiri::XML::Text.new("C", doc))
b.add_child(Nokogiri::XML::CDATA.new(doc, "D"))
b.add_child(Nokogiri::XML::Text.new("E", doc))
puts b.children.map { |n| [n.type, n.text] }.inspect
