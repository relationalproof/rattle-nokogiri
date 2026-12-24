require "nokogiri"

entities = Nokogiri::HTML4::NamedCharacters
puts %w[amp apos lt gt quot nbsp copy alpha trade].map { |key| entities[key] }.join("/")
puts entities["AMP"].nil?
puts entities["missing"].nil?
puts entities.get("alpha").name

doc = Nokogiri::XML("<notes><note id='7'>A &amp; B</note></notes>")
puts doc.root.name
puts doc.root.element_children.first["id"]
puts doc.root.element_children.first.content
puts doc.errors.empty?
puts doc.root.parent.equal?(doc)
puts doc.root.children.first.document.equal?(doc)

more = Nokogiri::XML.parse("<notes>a<![CDATA[b<c]]><!--abc--><empty/>d</notes>")
puts more.root.children.length
puts more.root.children.map { |child| child.type }.join("/")
puts more.root.children.map { |child| child.name }.join("/")
puts more.root.content
puts more.root.elements.length
puts more.root.elements.first.content.empty?
puts more.root.children[2].content
puts Nokogiri::XML("<root><x a='&quot;'/> z <y>一&#x4e8c;</y></root>").root.content
begin
  Nokogiri::XML("<a></b>") { |options| options.strict }
rescue Nokogiri::XML::SyntaxError
  puts "syntax error"
end

mixed = Nokogiri.XML("<r><x first='1' id='é' empty='' last='三'>字</x><y keep='ok'/></r>")
x = mixed.root.element_children.first
%w[first id empty last absent].each { |k| p [x.key?(k), x[k]] }
x["id"].replace("mutated")
x.name.replace("mutated")
puts [x.name, x["id"], x.content].join("/")
id = x.attribute("id")
x["new"] = "new"
puts x.attribute("id").equal?(id)
puts x.attribute_nodes.map { |a| [a.name, a.value].join("=") }.join("/")
puts mixed.root.element_children.last["keep"]
dense = Nokogiri.XML("<r>" + "<i/>x" * 1000 + "</r>")
puts dense.root.content.length
puts dense.xpath("//i").length
names = Nokogiri.XML("<r 項='文' data-name='é' data-note='あ'/>").root
%w[項 data-name data-note data-namE].each { |key| p [names[key], names[key]&.encoding] }

batch = Nokogiri.XML("<r><i><t>a</t> &amp; b</i><i><!--skip--><![CDATA[字]]></i><i/></r>")
nodes = batch.xpath("//i")
puts nodes.inner_text
puts Nokogiri::XML::NodeSet.new(batch, nodes.to_a.reverse).text
puts batch.xpath("//i | //t").text
puts batch.xpath("//i").first.children.text
nodes[1].children.first.content = "new"
puts nodes.text
