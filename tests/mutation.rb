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

cut = Nokogiri.XML("<r><g><i id='a'/><i id='b'/></g><g><i id='c'/></g></r>")
old = cut.xpath("//i")
group = old.first.parent
group.unlink
puts cut.xpath("//*").map(&:name).inspect
puts cut.css("i").map { |n| n["id"] }.inspect
puts group.xpath(".//i").map { |n| n["id"] }.inspect
puts cut.at_xpath("//i").equal?(old.last)
cut.root.add_child(group)
puts cut.xpath("//i").map { |n| n["id"] }.inspect
old.last.unlink
old.first.unlink
puts cut.xpath("//i").map { |n| n["id"] }.inspect
