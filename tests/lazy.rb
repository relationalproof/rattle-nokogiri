require "nokogiri"
# This test checks implementation guarantees that the upstream gem need not share.
def wrappers(doc)
  doc.send(:arena).instance_variable_get(:@nodes).length - 1
end

source = "<r>" + 200.times.map { |i| "<item id='#{i}'>#{i}</item>" }.join + "</r>"
doc = Nokogiri.XML(source)
raise unless doc.root.name == "r" && wrappers(doc) == 1
items = doc.root.element_children
raise unless items.length == 200 && wrappers(doc) == 201
raise unless items.last.text == "199" && wrappers(doc) == 201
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
