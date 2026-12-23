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
