require "nokogiri"
doc = Nokogiri.XML("<r><a id='x'/><a id='x'/><a id='y'/></r>")
query = "//a[@id='x']"
first = doc.at_xpath(query)
saved = doc.xpath(query)
saved << doc.root
puts doc.xpath(query).length
first["id"] = "y"
puts doc.xpath(query).length
puts doc.xpath("//a[@id='y']").length
first.attribute_nodes.first.value = "x"
puts doc.xpath(query).length
first.name = "b"
puts doc.xpath(query).length
puts doc.css("b").length
first.name = "a"
first.remove_attribute("id")
puts doc.xpath(query).length
first["id"] = "x"
puts doc.xpath(query).length
doc.root.add_child(first)
puts doc.at_xpath(query).equal?(first)
first.remove
puts doc.xpath(query).length
puts saved.length
doc.root.add_child(first)
puts doc.xpath(query).length
20.times { |i| doc.xpath("//a[@id='#{i}']") }
puts doc.xpath(query).length
puts doc.xpath("//a | //a").length
