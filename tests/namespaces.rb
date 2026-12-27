require "nokogiri"
doc = Nokogiri.XML(<<~XML)
  <r xmlns="urn:a" xmlns:p="urn:b">
    <p:x p:id="7" id="one"/>
    <x id="two"/>
    <x xmlns="" id="three"/>
    <box xmlns:p="urn:c"><p:x id="four"/></box>
  </r>
XML
puts doc.root.namespaces.sort.inspect
doc.xpath("//*").each { |node| puts [node.name, node.namespace&.prefix, node.namespace&.href].inspect }
puts doc.xpath("//xmlns:x").map { |n| n["id"] }
puts doc.xpath("//x").map { |n| n["id"] }
puts doc.css("p|x").map { |n| n["id"] }
puts doc.css("x").map { |n| n["id"] }
%w[urn:b urn:c urn:b].each do |uri|
  puts doc.xpath("//a:x", "a" => uri).map { |n| n["id"] }
end
puts doc.xpath("//p:*").length
n = doc.at_xpath("//p:x[@p:id='7']")
puts n.attribute_with_ns("id", "urn:b").value
puts n["p:id"]
puts doc.css("p|x[p|id]").length
n.attribute_with_ns("id", "urn:b").remove
puts doc.xpath("//p:x[@p:id]").length
puts n["id"]

# Reusing a context must keep earlier cache keys stable across changes.
doc = Nokogiri.XML("<r xmlns:a='urn:A' xmlns:b='urn:B'><a:x id='1'/><b:x id='2'/></r>")
ctx = Nokogiri::XML::XPathContext.new(doc)
path = "//n:x"
href = "urn:A"
ctx.register_ns("n", href)
puts ctx.evaluate(path).first["id"]
href.replace("urn:B")
puts ctx.evaluate(path).first["id"]
ctx.register_ns("n", href)
puts ctx.evaluate(path).first["id"]
path.replace("//r")
puts ctx.evaluate(path).first.name
ctx.register_ns("n", "urn:A")
puts ctx.evaluate("//n:x").first["id"]

doc = Nokogiri.XML("<r xmlns='urn:r' xmlns:p='urn:a'><p:g><x xml:lang='en'/></p:g><t xmlns:p='urn:b'><p:x/></t><p:x/></r>")
puts doc.xpath("//*").map { |e| [e.name, e.namespace&.href] }.inspect
puts doc.xpath("//*[@xml:lang]").first["xml:lang"]
puts doc.root.element_children.last.namespace.equal?(doc.root.element_children.first.namespace)

source = "<r xmlns:p='urn:p'>a<!--b--><p:x id='a'/><![CDATA[c]]><p:x id='b'/></r>"
doc = Nokogiri.XML(source)
source.clear
selected = doc.xpath("//p:x[@id='b']")
puts selected.first.equal?(doc.root.element_children.last)
puts doc.xpath("//p:*").map { |x| x["id"] }.inspect
selected.first["id"] = "changed"
puts doc.xpath("//p:x[@id='b']").empty?
puts doc.xpath("//p:x[@id='changed']").first.equal?(selected.first)

# Rebinding a prefix in the source must not change a query's expanded name.
doc = Nokogiri.XML("<r xmlns:t='urn:one'><t:a t:k='1'/><box xmlns:t='urn:two'><t:a t:k='2'/></box><t:a t:k='3'/></r>")
%w[urn:one urn:two].each do |uri|
  binding = {"v" => uri}
  old = doc.xpath("//v:a[@v:k]", binding)
  puts old.map { |n| n.attribute_with_ns("k", uri).value }.inspect
  hit = old.last
  hit.attribute_with_ns("k", uri).value = "changed"
  puts doc.xpath("//v:a[@v:k='changed']", binding).first.equal?(hit)
end

# A prefixed root can have a different default namespace for its children.
["", " xmlns='urn:default'"].each do |decl|
  doc = Nokogiri.XML("<p:r xmlns:p='urn:p'#{decl}><a><b p:k='茶' xml:lang='zh'/></a></p:r>")
  b = doc.root.element_children.first.element_children.first
  puts [b.namespace&.href, b.name, b["p:k"], b.attribute_with_ns("k", "urn:p").value, b["xml:lang"]].inspect
end

# Force the diverse-key fallback and verify every original attribute value.
[4, 18].each do |count|
  entries = Array.new(64) { |i| "<p:e#{i % count} p:v='#{i}'/>" }
  doc = Nokogiri.XML("<r xmlns:p='urn:p'>#{entries.join}</r>")
  puts doc.xpath("//p:*").map { |n| [n.name, n.attribute_with_ns("v", "urn:p").value] }.inspect
end

doc = Nokogiri.XML("<p:r xmlns:p='urn:p' xmlns='urn:def'><a p:k='one'/><b p:k='two'/></p:r>")
a, b = doc.root.element_children.to_a
a.namespace = nil
puts [doc.root.namespace.href, a.namespace, b.namespace.href, a.attribute_with_ns("k", "urn:p").value,
      b.attribute_with_ns("k", "urn:p").value].inspect
b.unlink
puts [b.namespace.href, b.attribute_with_ns("k", "urn:p").namespace.href, b.parent].inspect

doc = Nokogiri.XML("<r xmlns:x='urn:x'><a x:k='1'/><a x:k='2' foo='3'/></r>")
observed = []
decorator = Module.new
decorator.define_singleton_method(:extended) do |node|
  observed << [node.name, node.namespace&.href, node.value, node.parent.name]
end
doc.decorators(Nokogiri::XML::Attr) << decorator
doc.root.element_children.each { |n| n.attribute_with_ns("k", "urn:x") }
p observed

# A shared binding may reuse a key, but a dotted name is literal, a longer
# key is distinct and later attributes must remain visible.
long = "k" * 129
doc = Nokogiri.XML("<r xmlns:x='urn:x'><a x:#{long}='long'/><a x:a.b='first'/><a x:a.b='茶'/>" \
                   "<a x:axb='other'/><a x:a.bc='longer'/><a x:a.b='two' k='second'/><a k='plain'/></r>")
doc.root.element_children.each do |n|
  attr = n.attribute_with_ns("a.b", "urn:x")
  puts [attr&.value, n["k"], n.attribute_nodes.map(&:name)].inspect
end
doc = Nokogiri.XML("<r xmlns:x='u'><a x:k='1'/><a xmlns:x='v' x:k='2'/><a x:k='3'/></r>")
puts doc.root.element_children.map { |n| %w[u v].map { |uri| n.attribute_with_ns("k", uri)&.value } }.inspect

# First navigation may happen after the namespace index was invalidated.
ns = {"s" => "urn:s"}
doc = Nokogiri.XML("<svg xmlns='urn:s'><g><a/><use/><b/></g><g><use/></g><g><use/></g></svg>")
one, two, three = doc.xpath("//s:use", ns).to_a
puts [one.previous_sibling.name, one.next_sibling.name, one.parent.equal?(doc.root.element_children.first)].inspect
two.unlink
puts [two.parent, doc.root.element_children[1].children.size].inspect
three.add_previous_sibling(Nokogiri::XML::Node.new("prev", doc))
three.add_next_sibling(Nokogiri::XML::Node.new("next", doc))
puts three.parent.children.map(&:name).inspect
one.parent.add_child(three)
puts [one.parent.equal?(three.parent), three.previous_sibling.equal?(one.next_sibling)].inspect

doc = Nokogiri.XML("<r xmlns:x='urn:x'><a x:k='茶'/><b x:k=''/></r>")
doc.root.element_children.each do |element|
  attr = element.attribute_with_ns("k", "urn:x")
  attr.value.replace("copy")
  puts [attr.value, attr.parent.equal?(element), attr.document.equal?(doc)].inspect
  attr.value = "edited"
  puts [attr.value, element.attribute_with_ns("k", "urn:x").value].inspect
end

svg = Nokogiri.XML("<svg xmlns:x='urn:x'><use x:href='茶'/><use x:href=''/></svg>")
svg.root.element_children.each do |n|
  wrong = n.attribute_with_ns("href", "urn:y")
  right = n.attribute_with_ns("href", "urn:x")
  puts [wrong, right.value, right.equal?(n.attribute_nodes.first)].inspect
end

def parent_rows(set, key, local, uri)
  return set.parent_attribute_rows(key, local, uri) if set.respond_to?(:parent_attribute_rows)
  set.map do |node|
    owner = node.parent
    [owner&.element? ? owner[key] : nil, node.attribute_with_ns(local, uri)&.value]
  end
end

["", " xmlns:y='u'", " xmlns:y='v'"].each do |binding|
  doc = Nokogiri.XML("<r xmlns='s' xmlns:x='u'#{binding}><g id='茶'><a x:k=''/><a/><a id='1' x:k='水'/></g><g><a x:k='尾'/></g></r>")
  items = doc.xpath("//p:a", "p" => "s")
  puts parent_rows(items, "id", "k", "u").inspect
  puts parent_rows(items, "id", "k", "other").inspect
  puts parent_rows(items, "id", "x:k", "u").inspect
  items.first.parent["id"] = "new"
  items.last.unlink
  puts parent_rows(items, "id", "k", "u").inspect
end
