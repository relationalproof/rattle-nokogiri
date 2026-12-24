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

# Preserve order across repeated values, deep ancestors and mixed node kinds.
rng = Random.new(2718)
64.times do
  rows = Array.new(24) do |index|
    name = %w[a b].sample(random: rng)
    flag = rng.rand(2).zero? ? " flag=''" : ""
    klass = ["one", "two one", "ones", "one two"].sample(random: rng)
    "<#{name} id='#{index}' class='#{klass}'#{flag}>t<!--x--><![CDATA[c]]></#{name}>"
  end
  node = Nokogiri.XML("<r>" + rows.each_slice(4).map { |group| "<g>#{group.join}</g>" }.join + "</r>")
  results = [node.xpath("//*[@flag]"), node.xpath("//a[@flag='']"), node.css(".one"), node.xpath("//b")]
  puts results.map { |set| set.map { |entry| entry["id"] } }.inspect
end

xml = "<r>t<a><z><b id='skip'/></z></a><a><b id='1'/><!--gap--><b id='2'/></a><a/><c><b id='3'/></c></r>"
doc = Nokogiri.XML(xml)
%w[/r/a/b /r/*/b /*/*/* /r/a/*/b /r/c/b /r/b /r/a/b/z].each do |path|
  puts doc.xpath(path).map { |n| [n.name, n["id"]] }.inspect
end
puts doc.xpath("/r/a/b").first.equal?(doc.at_xpath("//b[@id='1']"))
