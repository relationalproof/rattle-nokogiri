require "nokogiri"

# Resolve the same paths natively and after a mutation forces expansion.
# The root marker is outside the selected fields.
source = "<r><a id='one' class='one two' x=''/><g><a id='two' class='two&#9;one' x='中'/>" \
         "<a id='three' class='ones' x='中'/></g><b id='four' x='中'/></r>"
doc = Nokogiri.XML(source)
query = lambda do
  sets = ["//a", "//*[@x]", "//a[@x='中']", "//*[@x='']", "//missing", "//g/a"].map do |path|
    doc.xpath(path)
  end
  sets << doc.css(".one")
  sets << doc.css("a.two")
  sets
end
before = query.call
doc.root["marker"] = "expanded"
after = query.call
before.zip(after).each do |left, right|
  raise "length changed" unless left.length == right.length
  left.each_with_index { |node, i| raise "identity changed" unless node.equal?(right[i]) }
  puts right.map { |n| n["id"] }.inspect
end
