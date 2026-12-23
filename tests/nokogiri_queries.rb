# Run the installed Searchable, CSS visitor and NodeSet, including after
# mutating a parsed document. A unique id makes order and duplicates visible.
require "nokogiri"

def queries(node, css, paths)
  paths.each do |path|
    set = css ? node.css(path) : node.xpath(path)
    first = css ? node.at_css(path) : node.at_xpath(path)
    raise "first result differs" unless first.equal?(set.first)
    raise "wrong document" unless set.document.equal?(node.document)
    puts [path, set.map { |entry| entry["id"] }.join(","), set.text].join(":")
  end
end

doc = Nokogiri.XML("<r id='root'><a id='one' class='red hot' lang='zh'>" +
  "A<a id='two' class='hot'><b id='three' title='a &amp; b'>B</b></a>" +
  "<b id='four' class='hotter'/>C<![CDATA[D]]><!--skip--></a>" +
  "<a id='five' class='red'/><b id='six'/></r>")
queries(doc, true, ["*", "a", "#one", "r > a", "a b", "a > b", "a a b", ".hot",
  "a.hot[lang='zh']", "a[lang]", "b[title='a & b']", "b, a", "a, .hot", "missing"])
queries(doc, false, ["r", "/r", "/r/*", "/r/a/b", "//b", "//a//b", "//a[@lang]",
  "//*[@id='three']", "//b | //a", "//b[@title=\"a & b\"]", "//missing"])
branch = doc.root.element_children.first
queries(branch, true, ["a", "*", "a b", "#one", "#six", "b, a"])
queries(branch, false, [".//a", "./b", "a/b", "//b", "/r/b", ".//*"])
raise "identity" unless doc.at_css("#three").equal?(branch.at_xpath("a/b"))
puts doc.search("a b").length
puts branch.at(".//b")["id"]
moved = doc.at_css("#four")
saved = branch.css("b")
doc.root.add_child(moved)
puts saved.length
puts branch.css("b").length
puts doc.xpath("/r/b").map { |node| node["id"] }.join(",")
moved.unlink
puts doc.at_css("#four").nil?
