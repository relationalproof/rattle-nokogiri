require "nokogiri"
doc = Nokogiri.XML("<r><g><x id='a'/><a id='b'/><a id='c' v='ab'/><a id='d' v='bc'/></g>" +
  "<g><a id='e' v='cd'/>text<!--ok--><a id='f'/></g><g><a id='g'/></g></r>")
def ids(nodes)
  puts nodes.map { |n| n["id"] }.inspect
end
%w[//a[1] //a[2] //a[0] //a[last()] //g[2]/a[1] //a[@v][1] //a[1][@v] //a[2][1]].each do |path|
  ids(doc.xpath(path))
end
%w[a:first-child a:last-child a:only-child a:nth-child(2) a:first-of-type a:nth-of-type(2)
   a[v^=a] a[v*=b]].each { |css| ids(doc.css(css)) }
ids(doc.xpath("//g/a[position() = 2]"))

middle = doc.at_xpath("//a[@id='c']")
%w[self::a[1] self::a[2] self::a[count(preceding-sibling::*)=2]
   self::a[count(following-sibling::*)=1] self::a[count(following-sibling::*)=0]].each do |path|
  ids(middle.xpath(path))
end
