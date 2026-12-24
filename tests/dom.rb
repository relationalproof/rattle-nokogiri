require "nokogiri"
src = "<!--before--><r>lead<a><b id='x'>文</b><b id='y'>two</b></a>" \
      "<a><!--skip--><b id='x'>three</b></a>tail<![CDATA[!]]></r><!--after-->"
doc = Nokogiri.XML(src)
src.clear
puts doc.children.map(&:name).inspect
puts doc.root.children.map(&:type).inspect
saved = doc.xpath("//b[@id='x']")
puts saved.map(&:text).inspect
puts saved.first.equal?(doc.root.element_children.first.children.first)
puts saved.first.parent.parent.equal?(doc.root)
puts doc.root.content
puts doc.root.element_children.first.previous.name
puts saved.last.previous.name
puts doc.root.next.content
saved.first["id"] = "z"
puts doc.xpath("//b[@id='x']").map(&:text).inspect
puts saved.first.equal?(doc.at_css("#z"))
saved.last.unlink
puts saved.last.parent.nil?
puts doc.root.content
puts saved.map(&:text).inspect
puts doc.root.document.equal?(doc)
doc = Nokogiri.XML("<r><a/><c><d>nested</d></c></r>")
doc.root << doc.create_element("after")
puts doc.root.children.map(&:name).inspect
puts doc.at_xpath("//d").text
