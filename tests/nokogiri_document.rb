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
