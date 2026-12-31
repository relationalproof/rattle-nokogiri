require "nokogiri"
# This test checks implementation guarantees that the upstream gem need not share.
def wrappers(doc)
  doc.send(:search_arena).instance_variable_get(:@nodes).length - 1
end

source = "<r>" + 200.times.map { |i| "<item id='#{i}'>#{i}</item>" }.join + "</r>"
doc = Nokogiri.XML(source)
raise unless doc.root.name == "r" && wrappers(doc) == 1
items = doc.root.element_children
raise unless items.length == 200 && wrappers(doc) == 1
raise unless items.last.text == "199" && wrappers(doc) == 2
text = items.first.children.first
text.content = "changed"
raise unless items.first.text == "changed"
items.last.remove
raise if doc.send(:arena)
raise unless doc.root.element_children.length == 199 && items.length == 200
raise unless items.first.children.first.equal?(text)
# Invalid markup must fail before any lazy read.
begin
  Nokogiri.XML(source + "<extra/>") { |opts| opts.strict }
  raise "accepted second root"
rescue Nokogiri::XML::SyntaxError
end
puts "lazy wrappers, text and expansion on edit"
doc = Nokogiri.XML(source)
hit = doc.at_xpath("//item[@id='199']")
raise unless hit.text == "199" && wrappers(doc) == 2
raise unless doc.at_css("item[id='199']").equal?(hit) && wrappers(doc) == 2
raise unless doc.xpath("//missing").empty? && wrappers(doc) == 2
hit["id"] = "updated"
raise if doc.at_xpath("//item[@id='199']")
raise unless doc.at_xpath("//item[@id='updated']").equal?(hit)
root = Nokogiri.XML("<r><g><a id='1'/></g><g><a id='2'/></g></r>")
a = root.at_xpath("//a[@id='2']")
raise unless wrappers(root) == 3
raise unless a.parent.equal?(root.root.element_children.last)
a.unlink
raise unless root.xpath("//a").length == 1
puts "selective materialization and invalidation"

mixed = Nokogiri.XML("<r>before<a/><!--text--><b/>after</r>")
selected = mixed.root.element_children
raise unless selected.length == 2 && wrappers(mixed) == 3
selected << mixed.root
raise unless mixed.root.element_children.length == 2
raise unless mixed.root.children[1].equal?(selected.first)
selected.last["changed"] = "yes"
raise unless mixed.root.children[3].equal?(selected[1]) && mixed.root.text == "beforeafter"
puts "element traversal skips non-element wrappers and preserves identity"

source = "<root name='文'>é</root>".freeze
saved = Nokogiri.XML(source)
100.times { Nokogiri.XML("<other/>") }
GC.start
raise unless saved.root["name"] == "文" && saved.root.text == "é"
puts "frozen input and owned result survive scratch buffer reuse"

doc = Nokogiri.XML("<r>" + "<i/>" * 12 + "</r>")
left = doc.root.element_children
right = doc.root.element_children
left << doc.root
left << left.first
raise unless left.length == 13 && right.length == 12
hits = doc.xpath("//i")
hits << doc.root
raise unless hits.length == 13 && doc.xpath("//i").length == 12
right.first.unlink
raise unless right.size == 12 && doc.root.element_children.size == 11
puts "copy on write for shared traversal and search results"

# Exercise both words across the 16-bit boundary, including cached hits.
wide = Nokogiri.XML("<r>" + "文" * 23000 + "<g><b>tail</b></g><a/></r>")
b = wide.at_xpath("//b")
g, a = wide.root.element_children.to_a
raise unless g.element_children.first.equal?(b) && b.text == "tail" && a.text.empty?
raise unless wide.root.children.first.content.bytesize == 69000
puts "large offsets and mixed sibling bounds"

feed = Nokogiri.XML("<rss><channel>t<item><title>A</title></item><item><title>B</title></item></channel></rss>")
items = feed.xpath("/rss/channel/item")
raise unless wrappers(feed) == 4 && items.length == 2
raise unless feed.root.xpath("./*/item").first.equal?(items.first)
raise unless feed.xpath("/rss/other/item").empty?
items.last.unlink
raise unless feed.xpath("/rss/channel/item").length == 1 && items.length == 2
puts "child-only paths leave deeper nodes untouched"

doc = Nokogiri.XML("<r><a><x id='old'/></a><b><y/></b></r>")
x = doc.at_xpath("//x")
arena = doc.send(:arena)
cache = arena.instance_variable_get(:@nodes)
x["id"] = "new"
x.name = "renamed"
raise unless cache.length == 4 && !doc.send(:arena) && x.name == "renamed"
a = x.parent
x.unlink
raise unless cache.length == 4 && a.children.empty? && !x.parent
b = doc.root.element_children.last
b.add_child(x)
raise unless b.children.last.equal?(x) && x.parent.equal?(b)
raise unless doc.at_xpath("//renamed[@id='new']").equal?(x)
puts "local edits preserve untouched subtrees and moved node identity"

svg = Nokogiri.XML("<svg xmlns='urn:s' xmlns:x='urn:x'><g><use x:k='1'/><use x:k='2'/></g></svg>")
ns = {"s" => "urn:s", "x" => "urn:x"}
index = svg.instance_variable_get(:@namespace_index)
raise unless index&.frozen? && !svg.instance_variable_get(:@namespace_source)
2.times do |i|
  hit = svg.at_xpath("//s:use[@x:k='#{i + 1}']", ns)
  raise unless hit.equal?(svg.xpath("//s:use", ns)[i]) && index.equal?(svg.instance_variable_get(:@namespace_index))
end
svg.root["id"] = "edited"
raise if svg.instance_variable_get(:@namespace_index)
raise unless svg.xpath("//s:use", ns).size == 2
long = "urn:" + "x" * 900
overflow = Nokogiri.XML("<r xmlns='#{long}'>" + "<e/>" * 40 + "</r>")
raise unless overflow.instance_variable_get(:@namespace_source)&.frozen?
raise unless overflow.xpath("//q:e", "q" => long).size == 40
puts "shared expanded names, invalidation and bounded overflow"

batch = Nokogiri.XML("<r><i>字<!--skip--><b>A</b></i><i><![CDATA[B]]></i><i/></r>")
rows = batch.xpath("//i")
raise unless rows.text == "字AB" && rows.inner_text == "字AB" && wrappers(batch) == 4
raise unless rows[1].text == "B" && wrappers(batch) == 4
rows.first.children.first.content = "new"
raise unless rows.text == "newAB"
puts "joined text without wrapping nested nodes and CDATA"

cuts = Nokogiri.XML("<r><g><a id='1'/><a id='2'/></g><g><a id='3'/><a id='4'/></g><a id='5'/></r>")
all = cuts.xpath("//a")
all[2].unlink
all.first.unlink
all[1].parent.unlink
raise unless cuts.send(:search_arena)
raise unless cuts.xpath("//a").to_a == [all[3], all[4]]
raise unless cuts.xpath("//*[@id]").first.equal?(all[3])
cuts.root.add_child(all.first)
raise if cuts.send(:search_arena)
raise unless cuts.xpath("//a").map { |n| n["id"] } == %w[4 5 1]
puts "nested and out-of-order subtree removals, then reattachment"

overlay = Nokogiri.XML("<r><a id='1'/><b id='2'/><a id='3'/><a id='4'/></r>")
a, b, c, d = overlay.root.element_children.to_a
previous = overlay.xpath("//a[@id]")
a["id"] = "5"
b.name = "a"
c.remove_attribute("id")
d.unlink
d["id"] = "6"
raise unless overlay.send(:search_arena)
raise unless overlay.xpath("//a[@id]").to_a == [a, b] && previous.to_a == [a, c, d]
raise unless overlay.at_xpath("//a[@id='5']").equal?(a)
raise unless overlay.xpath("//a[@id='6']").empty?
raise unless overlay.xpath("//a").to_a == [a, b, c]
puts "direct queries merge changed records before excluding detached subtrees"

doc = Nokogiri.XML("<r xmlns:p='urn:p'><a p:id='42' p:key='v'/></r>")
item = doc.root.element_children.first
raise unless item["p:id"] == "42" && !item.instance_variable_get(:@attrs)
key = +"p:id"
id = item.attribute(key)
attrs = item.instance_variable_get(:@attrs)
key.clear
raise unless attrs["p:key"].is_a?(String) && id.namespace.equal?(doc.root.namespace_definitions.first)
raise unless item.attribute_with_ns("id", "urn:p").equal?(id)
raise unless attrs["p:key"].is_a?(String)
raise if item.attribute_with_ns("missing", "urn:p")
id.unlink
raise if item.key?("p:id")
puts "qualified attributes materialize individually with stable namespace and key"

xml = "<r><i>skip<a/> <b>字<!--c--><b>A</b><![CDATA[<B>]]></b><c/></i><i/><i><a/></i></r>"
doc = Nokogiri.XML(xml)
items = doc.xpath("//i")
expected = [["", "字A<B>", ""], [], [""]]
raise unless items.element_text_rows == expected && wrappers(doc) == 4
raise unless items.element_text_rows.flatten.all? { |s| s.encoding == Encoding::UTF_8 }
fields = items.element_text_rows
fields.last.first << "changed"
raise unless items.element_text_rows == expected
raise unless doc.xpath("//missing").element_text_rows == []
reverse = Nokogiri::XML::NodeSet.new(doc, items.to_a.reverse)
raise unless reverse.element_text_rows == expected.reverse
items.first.element_children.first.content = "new"
raise unless items.element_text_rows == items.map { |n| n.element_children.map(&:text) }
puts "batch field boundaries, empty rows, UTF-8, reordered and edited sets"

drawing = Nokogiri.XML("<svg xmlns='urn:s' xmlns:x='urn:x'>" +
  Array.new(100) { |i| "<g><path/><!--gap--><use x:k='#{i}'/></g>" }.join + "</svg>")
nodes = drawing.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes)
raise unless nodes.size == 2
use = drawing.at_xpath("//s:use[@x:k='77']", ns)
raise unless nodes.size == 3 && use.attribute_with_ns("k", "urn:x").value == "77"
raise unless use.parent.namespace.equal?(drawing.root.namespace) && nodes.size == 4
raise unless use.equal?(drawing.root.element_children[77].element_children.last)
use.parent.unlink
raise unless drawing.xpath("//s:use", ns).size == 99
raise unless use.attribute_with_ns("k", "urn:x").value == "77"
dense = Nokogiri.XML("<r xmlns='urn:r'>" + "<a/>x" * 500 + "</r>")
raise unless dense.root.text == "x" * 500 && dense.xpath("//r:a", "r" => "urn:r").length == 500
puts "lazy qualified ancestors, mixed row offsets and detached scope"

catalog = Nokogiri.XML("<r><i sku='字'><b>A</b><!--c-->B</i><i sku=''/><i><![CDATA[X]]></i></r>")
items = catalog.xpath("//i")
expected = [["字", "AB"], ["", ""], [nil, "X"]]
raise unless items.attribute_text_rows("sku") == expected && wrappers(catalog) == 4
items.last.unlink
raise unless items.attribute_text_rows("sku") == expected && wrappers(catalog) == 4
items.first.element_children.first.unlink
raise unless items.attribute_text_rows("sku").first == ["字", "B"]
items.first["sku"] = "changed"
raise unless items.attribute_text_rows("sku").first == ["changed", "B"]
raise unless catalog.xpath("//none").attribute_text_rows("sku").empty?
puts "attribute and text batches preserve detached snapshots, missing and empty values"

mixed = Nokogiri.XML("<r><i>A<b>茶</b><!--ignore--><i><![CDATA[B]]></i></i><i>C</i></r>")
first = mixed.root.element_children.first
raise unless first.text == "A茶B" && wrappers(mixed) == 3
mixed.root.element_children.last.unlink
raise unless first.text == "A茶B"
mixed.at_xpath("//b").unlink
raise unless first.text == "AB"
puts "ordinary descendant text skips wrappers and respects newly removed descendants"

node = Nokogiri.XML("<r id='v' ids='long' k=''/>").root
raise unless node["id"] == "v" && node["ids"] == "long" && node["k"] == ""
raise unless node["i"].nil? && node["id\0v"].nil? && !node.key?("id\0v") && node["verylong" * 50].nil?
puts "attribute reads stop at key boundaries"

doc = Nokogiri.XML("<r><i/><i/></r>")
decorator = Module.new do
  def self.extended(set)
    raise unless set.document && set.empty?
  end
  def decorated? = true
end
doc.decorators(Nokogiri::XML::NodeSet) << decorator
set = doc.root.element_children
raise unless set.decorated? && set.size == 2 && set.document.equal?(doc)
raise unless doc.xpath("//missing").decorated? && doc.xpath("//i").decorated?
puts "node set decoration runs on the initialized document before snapshot members"

# Text ranges before, between and after deletions can use the record path.
catalog = Nokogiri.XML("<r>" + Array.new(5) { |i| "<p><v>#{i}</v><k>!</k></p>" }.join + "</r>")
products = catalog.root.element_children
products[1].unlink
products[3].unlink
raise unless products.map(&:text) == %w[0! 1! 2! 3! 4!]
raise unless catalog.root.text == "0!2!4!"
products[2].element_children.first.unlink
raise unless products[2].text == "!" && catalog.root.text == "0!!4!"
puts "mixed text ranges before, inside and after multiple cuts"

doc = Nokogiri.XML("<r xmlns:x='urn:x'><a before='v' x:k='1' after='w'/><a xmlns:x='urn:y' x:k='2'/></r>")
left, right = doc.root.element_children.to_a
raise if left.attribute_with_ns("missing", "urn:x")
attrs = left.instance_variable_get(:@attrs)
raise unless attrs.values.all?(String)
hit = left.attribute_with_ns("k", "urn:x")
raise unless hit.equal?(left.attribute("x:k")) && attrs["before"].is_a?(String) && attrs["after"].is_a?(String)
raise unless right.attribute_with_ns("k", "urn:y").value == "2" && !right.attribute_with_ns("k", "urn:x")
raise unless left.attribute_with_ns("before", nil).value == "v"
puts "namespace lookup skips unrelated attribute wrappers and honors shadowing"

keys = Array.new(140) { |i| "p:k#{i}='#{i}'" }.join(" ")
node = Nokogiri.XML("<r xmlns:p='urn:p'><a #{keys}/></r>").root.element_children.first
raise unless node.attribute_with_ns("k139", "urn:p").value == "139"
raise unless node.instance_variable_get(:@storage).instance_variable_get(:@parts).size == 128
raise unless Nokogiri.XML("<r a='b'/>").root.attribute_with_ns("a", nil).value == "b"
puts "bounded lexical cache still resolves uncached names"

feed = Nokogiri.XML("<item><title>茶</title><body><![CDATA[<p>文</p>]]></body><empty/></item>")
fields = feed.root.element_children
values = fields.map(&:text)
raise unless values == ["茶", "<p>文</p>", ""] && wrappers(feed) == 1
values.each { |value| value.replace("changed") }
raise unless fields.map(&:text) == ["茶", "<p>文</p>", ""]
raise unless fields[1].equal?(feed.at_xpath("//body"))
puts "RSS text and CDATA reads preserve element identity and return independent values"

block = "<p>茶<!--skip--><b>!</b><![CDATA[&]]></p>"
large = Nokogiri.XML("<r>start#{block * 256}end</r>")
expected = "茶!&" * 256
raise unless large.root.text == "start#{expected}end" && wrappers(large) == 1
first = large.at_xpath("//b")
first.unlink
raise unless large.root.text == "start茶&#{expected.delete_prefix("茶!&")}end"
puts "large subtree text skips comments and falls back after descendant removal"

doc = Nokogiri.XML("<r><v>茶🙂</v><v><![CDATA[冷水]]></v><!--字--></r>")
values = doc.root.element_children.map(&:text)
raise unless values == ["茶🙂", "冷水"]
values.each { |value| raise unless value.encoding == Encoding::UTF_8 && value.valid_encoding? }
values.first.force_encoding(Encoding::BINARY).clear
raise unless doc.root.text == "茶🙂冷水" && doc.root.children.last.content == "字"
puts "UTF-8 payload slices remain independent of binary record headers and caller edits"

rows = Array.new(512) { |i| "字<a id='#{i}'><b/></a><!--skip--><![CDATA[&]]>" }
doc = Nokogiri.XML("<r>#{rows.join}</r>")
known = doc.at_xpath("//a[@id='4']")
elements = doc.root.element_children
raise unless elements.size == 512 && elements[4].equal?(known) && wrappers(doc) == 2
raise unless elements.map { |node| node["id"].to_i } == (0...512).to_a
known.unlink
raise unless elements.size == 512 && doc.root.element_children.size == 511
raise unless elements.last.equal?(doc.root.element_children.last)
puts "wide mixed child scans preserve identity, order and pre-edit snapshots"

# Resolve interleaved ordinals before any child list has been materialized.
# The table includes non-elements even though current QName queries skip them.
doc = Nokogiri.XML("<r xmlns='urn:r'>茶<!--note--><![CDATA[&]]><a/></r>")
arena = doc.instance_variable_get(:@namespace_arena)
positions = doc.instance_variable_get(:@namespace_rows)
raise unless positions.frozen? && positions.bytesize == 20
begin
  arena.resolve_rows([5], positions)
  raise "accepted missing ordinal"
rescue IndexError
end
by_row = arena.resolve_rows([1, 2, 3, 4], positions)
raise unless by_row.map(&:node_type) == [3, 8, 4, 1]
raise unless by_row.map(&:content) == ["茶", "note", "&", ""]
raise unless by_row.zip(doc.root.children.to_a).all? { |a, b| a.equal?(b) && a.parent.equal?(doc.root) }
puts "qualified row lookup and child iteration share character and element wrappers"

# A source under 1 MiB can still produce records beyond the packed limit.
payload = "z" * 34
doc = Nokogiri.XML("<r>#{"<a>#{payload}</a>" * 20_000}</r>")
raise unless doc.root.instance_variable_get(:@limit) >= (1 << 20)
elements = doc.root.element_children
raise unless elements.size == 20_000 && elements.first.text == payload && elements.last.text == payload
hits = doc.xpath("/r/a")
raise unless hits.size == 20_000 && hits.last.equal?(elements.last)
puts "oversized encoded offsets keep the full-width traversal path"

doc = Nokogiri.XML("<r xmlns:p='urn:a' xmlns:q='urn:b'><g p:id='7' q:id='9'/></r>")
g = doc.root.element_children.first
id = g.attribute_with_ns("id", "urn:b")
raise unless id.equal?(g.attribute("q:id")) && id.namespace.prefix == "q"
id.value = "10"
raise unless g["q:id"] == "10" && g.attribute_with_ns("id", "urn:a").value == "7"
id.unlink
raise if g.attribute_with_ns("id", "urn:b")
raise unless g.attribute_nodes.map(&:value) == ["7"]
puts "direct namespace hits retain the lexical key through assignment and removal"

doc = Nokogiri.XML("<r><a>hi</a></r>")
[doc.root, doc.root.children.first.children.first, doc.create_element("fresh")].each do |node|
  raise unless node.line == 0 && !node.instance_variable_defined?(:@line)
  node.line = 42
  raise unless node.line == 42
  node.line = nil
  raise unless node.line.nil?
end
puts "default line numbers consume no instance slot and explicit assignments take precedence"

ids = Nokogiri.XML("<r><a id='' /><a ids='no' id='茶'/><a i='x' id='ok'/><a ID='a'/><a/></r>").root.element_children
raise unless ids.map { |n| n["id"] } == ["", "茶", "ok", nil, nil]
raise unless ids.map { |n| n.key?("id") } == [true, true, true, false, false]
ids.first["id"] = "new"
raise unless ids.first["id"] == "new"
puts "first-field id lookup respects length, case, empty values and edits"

svg = Nokogiri.XML("<svg xmlns:x='urn:x'><use x:href='茶&amp;水'/><use x:href=''/></svg>")
first, last = svg.root.element_children.to_a
raise if first.attribute_with_ns("missing", "urn:x")
raise if first.attribute_with_ns("href", "urn:other") || first.instance_variable_get(:@attrs)
raise unless first["x:href"] == "茶&水"
attr = first.attribute_with_ns("href", "urn:x")
raise unless attr.instance_variable_get(:@value).is_a?(Integer)
attr.value.clear
attr.unlink
raise if first.key?("x:href")
raise unless [attr.value, attr.text, attr.inner_text, attr.to_s] == ["茶&水"] * 4
empty = last.attribute("x:href")
raise unless empty.value.empty?
empty.value = "new"
raise unless last["x:href"] == "new" && empty.content == "new"
puts "single SVG fields stay encoded until read, including detached and overwritten values"

groups = Array.new(5) { |i| "<g id='#{i}'>#{"<item/><item/><!--gap--><skip/><item/>" * 100}</g>" }
doc = Nokogiri.XML("<r>#{groups.join}</r>")
known = doc.at_xpath("//item")
items = doc.xpath("/r/g/item")
raise unless items.size == 1500 && items.first.equal?(known)
items.each_with_index do |item, i|
  raise unless item.parent["id"] == (i / 300).to_s
end
raise unless items.last.equal?(doc.root.element_children.last.element_children.last)
raise unless doc.xpath("/r/g/missing").empty?
items.first.unlink
raise unless items.length == 1500 && doc.xpath("/r/g/item").size == 1499
puts "packed child paths preserve identity across siblings, gaps, parent changes and edits"

node = Nokogiri.XML("<r id='a' name='' data='#{'茶' * 512}'/>").root
raise unless node.key?("id") && node.key?("name") && node.key?("data")
raise if node.key?("dat") || node.key?(nil) || node.instance_variable_get(:@attrs)
raise unless node["data"] == "茶" * 512 && node["name"] == ""
puts "presence checks stop before value decoding on the first and later fields"

feed = Nokogiri.XML("<r><t>a</t><t><![CDATA[茶]]></t><t>b<!--note-->c</t></r>")
titles = feed.root.element_children
3.times do
  values = titles.map(&:text)
  raise unless values == ["a", "茶", "bc"] && values.all?(&:valid_encoding?)
  values.each(&:clear)
end
raise unless wrappers(feed) == 1
titles[1].children.first.content = "revised"
raise unless titles.map(&:text) == ["a", "revised", "bc"]
puts "warm RSS text reads share encoding metadata and still observe edited CDATA"

doc = Nokogiri.XML("<r>#{'a<!--note--><x/>b<![CDATA[茶]]>' * 110}</r>")
raise unless doc.root.instance_variable_get(:@limit).between?(4096, 16_383)
raise unless doc.root.element_children.size == 110 && wrappers(doc) == 1
raise unless doc.root.text == "ab茶" * 110
puts "medium mixed sibling ranges bypass character wrappers"

doc = Nokogiri.XML("<r><a id='1'>one</a><a id='2'>two</a></r>")
pairs = doc.root.element_children
reversed = Nokogiri::XML::NodeSet.new(doc, pairs.to_a.reverse)
raise unless reversed.attribute_text_rows("id") == [["2", "two"], ["1", "one"]]
fresh = doc.create_element("a")
mixed = Nokogiri::XML::NodeSet.new(doc, [pairs.first, fresh])
raise unless mixed.attribute_text_rows("id") == [["1", "one"], [nil, ""]]
raise unless doc.root.xpath("absent/child").empty?
raise unless doc.xpath("//a" + " " * 4100).length == 2
raise unless doc.xpath("/p:r", "p" => "urn:absent").empty?
raise if fresh.attribute_with_ns("unknown", nil)
fresh["added"] = "yes"
raise unless fresh.attribute_with_ns("added", nil).value == "yes"
puts "ordered batch fallbacks and uncached queries retain public semantics"

doc = Nokogiri.XML("<r xmlns='urn:a'><a k='xy'/><a/></r>")
binding = {"p" => "urn:a"}
raise unless doc.xpath("//p:a[starts-with(@k,'x')]", binding).size == 1
raise unless doc.xpath("//p:a[@k='xy']", binding).size == 1
raise unless doc.xpath("//p:a[@k='x\0y']", binding).empty?
puts "qualified predicates bypass the index for unsupported operators and embedded NUL"

doc = Nokogiri.XML("<r xmlns:x='urn:x'><a x:k='one'/><a x:k='two'/><a x:k='three'/></r>")
a, b, c = doc.root.element_children.to_a
first = a.attribute_with_ns("k", "urn:x")
raise unless first.equal?(a.instance_variable_get(:@attrs))
raise unless first.equal?(a.attribute_with_ns("k", "urn:x"))
raise if a.attribute_with_ns("k", nil) || a.attribute_with_ns("other", "urn:x")
raise unless a.attribute("x:k").equal?(first) && a.attribute_nodes == [first]
raise if a.key?("k") || a["other"] || a.attribute("k")
raise unless a["x:k"] == "one" && a.instance_variable_get(:@attrs).equal?(first)
a["extra"] = "value"
raise unless a["x:k"] == "one" && a["extra"] == "value"
second = b.attribute_with_ns("k", "urn:x")
second.value = "new"
raise unless b.key?("x:k") && b["x:k"] == "new"
third = c.attribute_with_ns("k", "urn:x")
third.unlink
raise unless c.attribute_nodes.empty? && third.value == "three"
puts "sole namespace hits skip the attribute hash and promote only on structural edits"

plain = Nokogiri.XML("<r a='A' b='B'/>").root
raise if plain.attribute_with_ns("a", "urn:other")
raise unless plain.attribute_with_ns("b", nil).value == "B"
raise unless plain.attribute_with_ns("b", nil).equal?(plain.attribute("b"))
raise if plain.attribute_with_ns("absent", nil)
puts "unqualified attribute lookup checks all fields and respects a requested URI"

a, b = Nokogiri.XML("<r><a k='A'/><b k='B'/></r>").root.element_children.to_a
attr = a.attribute_with_ns("k", nil)
raise unless attr.equal?(a.attribute_with_ns("k", nil)) && a.attribute_nodes.first.equal?(attr)
raise unless b.attribute_with_ns("k", nil).value == "B" && b["k"] == "B"
raise if Nokogiri.XML("<r>text</r>").root.children.first.attribute_with_ns("k", nil)
puts "plain single hits retain identity through enumeration and reads"

source = "<rss><channel>" + ("<item><title>字</title><id>1</id></item>" * 500) + "</channel></rss>"
doc = Nokogiri.XML(source)
items = doc.xpath("/rss/channel/item")
last_title = items.last.element_children.first
raise unless items.length == 500 && wrappers(doc) == 5
raise unless doc.xpath("//title").last.equal?(last_title)
raise unless items.last.children.first.equal?(last_title)
last_title.content = "edited"
raise unless items.last.element_children.map(&:text) == ["edited", "1"]
raise unless items.first.element_children.map(&:text) == ["字", "1"]
puts "packed path, direct scan and lazy children share wrappers across edits"

[3, 300].each do |count|
  rows = "<i/>" * count
  root = Nokogiri.XML("<r>#{rows}</r>").root
  elements = root.element_children
  raise unless elements.length == count
  raise unless elements.to_a.first.name == "i" # Materialize before testing shared storage.
  all = root.children
  raise unless all.instance_variable_get(:@members).equal?(elements.instance_variable_get(:@members))
  elements.first.unlink
  raise unless root.children.length == count - 1 && elements.length == count && all.length == count
  ["text#{rows}", "#{rows}<!--tail-->", "#{rows}<![CDATA[字]]><b/>"].each do |body|
    root = Nokogiri.XML("<r>#{body}</r>").root
    elements = root.element_children
    raise unless root.children.length == elements.length + 1
    raise unless root.children.select(&:element?) == elements.to_a
  end
end
puts "only contiguous sibling snapshots can supply all children"

doc = Nokogiri.XML("<r><a/><b/></r>")
item = doc.root.element_children.first
item.replace(item)
item.add_previous_sibling(item)
item.add_next_sibling(item)
raise unless doc.root.children.map(&:name) == %w[a b] && item.parent.equal?(doc.root)
puts "self-replacement and self-insertion leave both siblings attached"

doc = Nokogiri.XML("<r><a k='one'/><b k='two'/></r>")
a, b = doc.root.children.to_a
first, second = a.attribute("k"), b.attribute("k")
a.send(:detach, b)
a.send(:detach, second)
raise unless b.parent.equal?(doc.root) && doc.xpath("//b").first.equal?(b)
raise unless doc.send(:arena) && a.attribute("k").equal?(first) && b.attribute("k").equal?(second)
raise unless a["k"] == "one" && b["k"] == "two"
second.unlink
b.unlink
raise unless doc.xpath("//b").empty? && doc.root.children.to_a == [a]
puts "foreign detach preserves the query index and same-key attributes"

doc = Nokogiri.XML("<r><item>skip<a>文<b>!</b></a><!--note--><b><![CDATA[茶]]></b><c/></item></r>")
item = doc.at_xpath("//item")
fields = item.element_children
raise unless fields.map(&:text) == ["文!", "茶", ""] && wrappers(doc) == 2
known = doc.xpath("//b").last
def known.text = "custom"
raise unless fields.map(&:text) == ["文!", "custom", ""] && fields[1].equal?(known)
puts "nested text projection skips fresh wrappers and dispatches to existing ones"

item = Nokogiri.XML("<r><item><a>A</a></item></r>").at_xpath("//item")
fields = item.element_children
begin
  Nokogiri::XML::Element.define_method(:text) { "override" }
  raise unless fields.map(&:text) == ["override"]
ensure
  Nokogiri::XML::Element.send(:remove_method, :text)
end
puts "deferred snapshots honor a replacement element text method"

doc = Nokogiri.XML("<r>#{"<a>茶<b>!</b></a>skip<!--x--><b/>" * 300}</r>")
set = doc.root.element_children
expected = ["茶!", ""] * 300
raise unless set.map(&:content) == expected && set.map(&:inner_text) == expected
raise unless wrappers(doc) == 1
last = doc.xpath("//b").last
def last.content = "changed"
raise unless set.map(&:content).last == "changed" && set.last.equal?(last)
puts "wide root text reads avoid wrappers until a custom reader is present"

source = "<r><i id='a'><v>茶</v></i><i><v>B</v></i></r>"
raise unless Nokogiri.XML(source).root.element_children.element_text_rows == [["茶"], ["B"]]
raise unless Nokogiri.XML(source).root.element_children.attribute_text_rows("id") == [["a", "茶"], [nil, "B"]]
raise unless Nokogiri.XML(source).root.element_children.inner_text == "茶B"
puts "deferred root snapshots retain joined and tabular text APIs"

doc = Nokogiri.XML("<r>skip<i id=''><a>茶</a><!--gap--><b/></i><i/><i id='c'><v><![CDATA[&]]></v></i></r>")
set = doc.root.element_children
raise unless set.attribute_text_rows("id") == [["", "茶"], [nil, ""], ["c", "&"]]
raise unless set.element_text_rows == [["茶", ""], [], ["&"]] && wrappers(doc) == 1
raise unless set.attribute_text_rows(:id) == [["", "茶"], [nil, ""], ["c", "&"]]
raise unless wrappers(doc) == 4
doc = Nokogiri.XML("<r><i><b>text</b></i></r>")
before = doc.root.element_children
doc.at_xpath("//b").unlink
raise unless before.element_text_rows == [[]]
doc = Nokogiri.XML("<r><i k='a'/></r>")
before = doc.root.element_children
doc.decorators(Nokogiri::XML::Node) << Module.new
raise unless before.attribute_text_rows("k") == [["a", ""]]
doc = Nokogiri.XML("<r>#{"<i>#{'x' * 34}</i>" * 20_000}</r>")
raise unless doc.root.element_children.attribute_text_rows("k").size == 20_000
puts "direct child batches preserve empty values and fall back on edits, decorators and wide offsets"

doc = Nokogiri.XML("<r xmlns:p='urn:p'><a p:a.b='first'/><b p:a.b='茶'/><c p:axb='x'/><d p:a.bc='long'/><e z='1' p:a.b='last'/></r>")
a, b, c, d, e = doc.root.element_children.to_a
key = +"p:a.b"
raise unless a[key] == "first"
key.replace("other")
raise unless b.key?("p:a.b") && b["p:a.b"] == "茶"
raise if c.key?("p:a.b") || d["p:a.b"]
raise unless e["p:a.b"] == "last"
puts "repeated qualified lookups preserve literal names, boundaries and mutable keys"

source = "<svg xmlns='urn:s'><outer><inner><use/><use/></inner></outer></svg>"
doc = Nokogiri.XML(source)
a, b = doc.xpath("//s:use", "s" => "urn:s").to_a
nodes = doc.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes)
raise unless nodes.length - 1 == 3
inner = a.freeze.parent
raise unless nodes.length - 1 == 4 && b.parent.equal?(inner)
raise unless inner.parent.parent.equal?(doc.root) && nodes.length - 1 == 5
doc = Nokogiri.XML(source)
hit = doc.at_xpath("//s:use", "s" => "urn:s")
seen = []
doc.decorators(Nokogiri::XML::Node) << Module.new { define_singleton_method(:extended) { |n| seen << n.name } }
raise unless hit.parent.name == "inner" && seen == %w[outer inner]
puts "shared parents materialize one level at a time and honor late decorators"

doc = Nokogiri.XML("<r>#{"outside<i>茶<b>!</b></i><!--x--><i><![CDATA[聲]]></i>" * 300}</r>")
set = doc.root.element_children
raise unless set.text == "茶!聲" * 300 && wrappers(doc) == 1
set.text.replace("changed")
raise unless set.inner_text == "茶!聲" * 300 && set.size == 600
doc = Nokogiri.XML("<r><i>one</i></r>")
item = doc.at_xpath("//i")
def item.inner_text = "custom"
raise unless doc.root.element_children.text == "custom"
doc = Nokogiri.XML("<r><a>A</a><b>B</b></r>")
set = doc.root.element_children
doc.decorators(Nokogiri::XML::Element) << Module.new { def inner_text = "decorated" }
raise unless set.inner_text == "decorateddecorated"
puts "joined element snapshots skip non-elements and preserve singletons and decorators"
doc = Nokogiri.XML("<r><a>A</a><b>B</b></r>")
set = doc.root.element_children
doc.at_xpath("//a").content = "new"
raise unless set.text == "newB"

doc = Nokogiri.XML("<r><a>start</a><b/></r>")
left, right = doc.root.element_children.to_a
text = left.children.first
saved = {}
40.times do |i|
  text.content = "v#{i}"
  saved[i] = text.parent.children if i % 7 == 0
  (i.even? ? right : left).add_child(text)
  GC.start if i % 5 == 0
end
saved.each do |i, set|
  raise unless set.text == "v#{i}" && set.first.parent.nil?
end
puts "live text snapshots retain detached values through repeated moves and GC"

entry = Nokogiri.XML("<entry id='茶'/>").root
raise if entry.attribute("missing")
raise unless entry.instance_variable_get(:@attrs)["id"].is_a?(Integer)
raise unless entry["id"] == "茶"
puts "ordinary lexical misses retain the encoded value for subsequent reads"

doc = Nokogiri.XML("<r>#{"outside<a><b/></a><!--c-->" * 400}</r>")
set = doc.root.element_children
raise unless set.size == 400 && doc.root.element_children.length == 400 && wrappers(doc) == 1
first = doc.at_xpath("//a")
first.unlink
raise unless set.length == 400 && doc.root.element_children.size == 399
raise unless set.first.equal?(first)
set << doc.root
raise unless set.size == 401
doc = Nokogiri.XML("<r>#{"<!--empty-->" * 500}</r>")
raise unless doc.root.element_children.empty? && wrappers(doc) == 1
doc = Nokogiri.XML("<r>#{"<i/>" * 400}</r>")
set = doc.root.element_children
doc.decorators(Nokogiri::XML::Node) << Module.new
raise unless set.size == 400 && wrappers(doc) == 401
puts "element counts preserve old snapshots, zero matches and late decorators"

doc = Nokogiri.XML("<r xmlns='urn:s' xmlns:x='urn:x'><g id='茶'><a x:k='here'/></g></r>")
items = doc.xpath("//s:a", "s" => "urn:s")
nodes = doc.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes)
size = nodes.size
rows = items.parent_attribute_rows("id", "k", "urn:x")
raise unless rows == [["茶", "here"]] && nodes.size == size
rows.first.first.clear
raise unless items.first.parent["id"] == "茶"
raise unless items.parent_attribute_rows("id", "k", "urn:x") == [["茶", "here"]]
doc.decorators(Nokogiri::XML::Node) << Module.new
raise unless items.parent_attribute_rows("id", "k", "urn:x") == [["茶", "here"]]
raise unless doc.xpath("//s:z", "s" => "urn:s").parent_attribute_rows("id", "k", "urn:x").empty?
puts "batched parent fields avoid ancestor wrappers and preserve independent reads"

doc = Nokogiri.XML("<r>#{"skip<!--c--><i/>" * 500}</r>")
rows = doc.root.element_children
first, last = rows.first, rows[-1]
raise unless rows[499].equal?(last) && first.equal?(rows[-500]) && wrappers(doc) == 3
raise if rows[-501] || rows[500]
raise unless rows.length == 500 && rows[0, 1].first.equal?(first)
raise unless rows.last.equal?(last) && wrappers(doc) == 501
doc = Nokogiri.XML("<r>#{"<i/>" * 300}</r>")
rows = doc.root.element_children
doc.decorators(Nokogiri::XML::Node) << Module.new
raise unless rows.first && wrappers(doc) == 301
raise unless doc.root.element_children[1].equal?(rows[1])
puts "wide random access preserves negative indices, slices, identity and decorator order"
doc = Nokogiri.XML("<r>#{"<i/>" * 300}</r>")
a, b = doc.root.element_children, doc.root.element_children
known = a[123]
raise unless a.to_a[123].equal?(known) && b[123].equal?(known)
puts "concurrent element snapshots reuse materialized siblings"

html_doc = Nokogiri::HTML4::Document.new
html_doc.decorators(Nokogiri::XML::Element) << Module.new do
  def parent = raise("construction must follow the parsed nesting")
end
frag = Nokogiri::HTML4::DocumentFragment.new(html_doc, "<div><p>a<b>b</b>c</p><i>d</i></div><p>e</p>")
raise unless frag.children.map(&:text) == %w[abcd e]
raise unless frag.children.first.element_children.map(&:name) == %w[p i]
puts "HTML close events honor input nesting without decorator navigation"

doc = Nokogiri.XML("<r><a>A</a><b>B</b><c/></r>")
a, b, c = doc.root.element_children.to_a
source, tail = a.children.first, b.children.first
b.add_child(source)
source.add_previous_sibling(tail)
raise unless b.children.length == 1 && b.text == "BA"
c.add_child(source)
source.add_next_sibling(Nokogiri::XML::Node.new("end", doc))
raise unless c.children.map(&:name) == %w[text end]
puts "self insertion by merged identity is inert and detached handles remain usable pivots"

source = "<svg xmlns='urn:s' xmlns:x='urn:x'>" + Array.new(64) { |i| "<g id='#{i}'><a x:k='茶#{i}'/></g>" }.join + "</svg>"
doc = Nokogiri.XML(source)
binding = {"s" => "urn:s"}
items = doc.xpath("//s:a", binding)
again = doc.xpath("//s:a", binding)
nodes = doc.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes)
raise unless items.size == 64 && nodes.size == 2 && items[64].nil?
raise unless items.parent_attribute_rows("id", "k", "urn:x").last == ["63", "茶63"] && nodes.size == 2
last = items[-1]
raise unless nodes.size == 3 && last.equal?(again.last) && last.parent["id"] == "63"
raise unless again.parent_attribute_rows("id", "k", "urn:x").last == ["63", "茶63"]
items << doc.root
raise unless items.size == 65 && again.size == 64 && again.to_a.last.equal?(last)
last.unlink
raise unless again.last.parent.nil? && doc.xpath("//s:a", binding).size == 63
doc = Nokogiri.XML(source)
items = doc.xpath("//s:a", binding)
doc.decorators(Nokogiri::XML::Element) << Module.new { def marker = :decorated }
raise unless items.first.marker == :decorated && items.first.parent.marker == :decorated
puts "large namespace snapshots keep packed offsets through counts, indexing, edits and late decoration"

doc = Nokogiri.XML("<r>#{"gap<i id='a'>茶<b>!</b></i><!--x--><i>B</i>" * 300}</r>")
items = doc.root.element_children
last = items.last
raise unless wrappers(doc) == 2
walks = 0
trace = TracePoint.new(:call) { |event| walks += 1 if event.method_id == :siblings }
trace.enable do
  raise unless items.text == "茶!B" * 300
  raise unless items.attribute_text_rows("id") == [["a", "茶!"], [nil, "B"]] * 300
end
raise unless walks.zero? && wrappers(doc) == 2
last["id"] = "updated"
raise unless items.attribute_text_rows("id").last == ["updated", "B"]
raise unless items.to_a.last.equal?(last)
puts "indexed mixed siblings share one traversal with joined text and attribute batches"

source = "<r>" + Array.new(300) { |i| "<g><i k='#{i}'><a>字</a>!<b>#{i}</b></i><gap/></g>" }.join + "</r>"
doc = Nokogiri.XML(source)
hits = doc.xpath("/r/g/i")
other = doc.xpath("/r/g/i")
raise unless hits.length == 300 && hits[300].nil? && wrappers(doc) == 1
raise unless hits.element_text_rows == Array.new(300) { |i| ["字", i.to_s] }
raise unless hits.attribute_text_rows("k") == Array.new(300) { |i| [i.to_s, "字!#{i}"] }
raise unless hits.inner_text == (0...300).map { |i| "字!#{i}" }.join && wrappers(doc) == 1
last = hits.last
raise unless last.equal?(other[-1]) && wrappers(doc) == 3
last.define_singleton_method(:text) { "last" }
raise unless hits.map(&:text).last == "last"
hits << doc.root
raise unless other.length == 300 && hits.length == 301
doc = Nokogiri.XML(source)
hits = doc.xpath("/r/g/i")
last = hits.last
last.unlink
raise unless hits.last.equal?(last) && hits.last.parent.nil? && doc.xpath("/r/g/i").size == 299
doc = Nokogiri.XML(source)
hits = doc.xpath("/r/g/i")
doc.decorators(Nokogiri::XML::Element) << Module.new { def marker = :decorated }
raise unless hits.first.marker == :decorated && hits.last.parent.marker == :decorated
raise unless Nokogiri.XML(source).xpath("/r/g/i").first.parent.name == "g"
puts "packed absolute paths span parents without eager wrappers and retain snapshots after edits"

fragment = Nokogiri::HTML4::DocumentFragment.new(Nokogiri::HTML4::Document.new, "<p>a<b>b</b> <i>c</i> <u>d</u> 茶</p>")
left, right, tail = fragment.children.first.children.to_a.values_at(2, 4, 6)
raise unless left.instance_variable_get(:@value).equal?(right.instance_variable_get(:@value))
left.content.replace("outside")
raise unless left.content == " " && left.content.encoding == Encoding::UTF_8
left.content = "edited"
raise unless right.content == " " && tail.content == " 茶"
puts "shared HTML separators retain independent public text values and edits"

# 13-byte header, "i\0", "k\0", value, NUL and the final empty key.
source = "<r xmlns='urn:s'>" + [235, 236, 237, 300].map { |n| "<i k='#{"a" * n}'/>" }.join + "<i>茶</i></r>"
doc = Nokogiri.XML(source)
rows = doc.xpath("//s:i", "s" => "urn:s")
raise unless rows.map { |n| n["k"]&.bytesize } == [235, 236, 237, 300, nil]
raise unless rows.map(&:text) == ["", "", "", "", "茶"]
raise unless rows.map { |n| n.children.size } == [0, 0, 0, 0, 1]
raise unless rows.all? { |n| n.parent.equal?(doc.root) }
puts "namespace offsets decode empty spans at the one-byte boundary and preserve nonempty elements"

labels = "<text/><text>茶</text><text>a<tspan>b</tspan><![CDATA[c]]></text>"
doc = Nokogiri.XML("<svg xmlns='urn:s'>#{labels * 80}</svg>")
rows = doc.xpath("//s:text", "s" => "urn:s")
nodes = doc.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes)
raise unless rows.map(&:text) == ["", "茶", "abc"] * 80 && nodes.size == 2
rows.map(&:content).first.replace("local")
raise unless rows.map(&:inner_text) == ["", "茶", "abc"] * 80 && nodes.size == 2
rows.last.define_singleton_method(:text) { "override" }
raise unless rows.map(&:text).last == "override"
doc = Nokogiri.XML("<svg xmlns='urn:s'>#{labels * 80}</svg>")
rows = doc.xpath("//s:text", "s" => "urn:s")
rows.first.content = "edited"
raise unless rows.map(&:text).first == "edited"
doc = Nokogiri.XML("<r>#{labels * 400}</r>")
rows = doc.xpath("/r/text")
raise unless rows.map(&:text) == ["", "茶", "abc"] * 400 && wrappers(doc) == 1
puts "packed path and namespace text projections honor overrides, UTF-8, CDATA and edits"

source = "<svg xmlns='urn:s' xmlns:x='urn:x'><outer id='O'><g x:k='G'><use/></g></outer></svg>"
doc = Nokogiri.XML(source)
hit = doc.at_xpath("//s:use", "s" => "urn:s")
group = hit.parent
raise unless group.instance_variable_get(:@parent).negative?
raise unless group["x:k"] == "G" && hit.parent.equal?(group)
groups = doc.xpath("//s:g", "s" => "urn:s")
raise unless groups.parent_attribute_rows("id", "k", "urn:x") == [["O", "G"]]
outer = group.parent
raise unless outer.equal?(doc.root.children.first) && outer.parent.equal?(doc.root)
group.unlink
raise unless hit.parent.equal?(group) && group.parent.nil? && outer.children.empty?
doc.root.add_child(group)
raise unless group.parent.equal?(doc.root) && hit.parent.parent.equal?(doc.root)
puts "deferred ancestor words survive indexed reuse, batch reads, unlink and reparenting"

body = "<g extra='t' id='茶'><i/><i x:k=''/><i k='other' x:k='字'/></g>" \
       "<g><i x:k='&amp;'/></g><g id=''><i/></g>"
doc = Nokogiri.XML("<r xmlns='urn:s' xmlns:x='urn:x'>#{body * 20}</r>")
hits = doc.xpath("//s:i", "s" => "urn:s")
expected = [["茶", nil], ["茶", ""], ["茶", "字"], [nil, "&"], ["", nil]] * 20
rows = hits.parent_attribute_rows("id", "k", "urn:x")
raise unless rows == expected
rows.first.first.replace("local")
raise unless rows[1].first == "茶" && hits.parent_attribute_rows("id", "k", "urn:x") == expected
raise unless doc.instance_variable_get(:@namespace_arena).instance_variable_get(:@nodes).size == 2
hits.first.parent["id"] = "edited"
raise unless hits.parent_attribute_rows("id", "k", "urn:x").take(3) == [["edited", nil], ["edited", ""], ["edited", "字"]]
puts "native parent fields preserve order, repeated values, missing keys, empty UTF-8 strings and edits"
