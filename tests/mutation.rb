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

# Warm both the native and Ruby caches, remove a middle subtree and compare
# the surviving object identities before and after fallback to the mutable tree.
32.times do |round|
  groups = Array.new(5 + round / 5) do |i|
    "<g><n id='#{i}' class='tag'/><n id='#{i}b'/></g>"
  end
  tree = Nokogiri.XML("<r>#{groups.join}</r>")
  old = tree.css("n.tag").to_a
  cut = old[round % old.size].parent
  cut.remove
  current = tree.css("n.tag").to_a
  raise unless current.zip(old.reject { |n| n.parent.equal?(cut) }).all? { |a, b| a.equal?(b) }
  puts current.map { |n| n["id"] }.inspect
  current.first["class"] = "changed"
  puts tree.css("n.tag").map { |n| n["id"] }.inspect
  tree.root.add_child(cut)
  puts tree.xpath("/r/g/n").map { |n| n["id"] }.inspect
end
