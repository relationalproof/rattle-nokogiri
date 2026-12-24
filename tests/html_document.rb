require "nokogiri"
[
  "<html><head><meta name='author' content='test'></head><body></body></html>",
  "<html><head></head><body></body></html>",
  "<html><head><meta http-equiv='Content-Type' content='text/html; charset=UTF-8'></head><body></body></html>",
  "<!DOCTYPE html><html><head><title>Demo &amp; Test</title></head><body><p>x</p></body></html>",
  "<html><body><div>x</div></body></html>", "<p>one<br>two</p>",
  "<body>one</body>", "hello <b>hi</b>", "<html><p>open"
].each do |markup|
  doc = Nokogiri::HTML4(markup)
  puts [doc.html?, doc.root.name, doc.root.children.map(&:name), doc.title, doc.at_css("body").inner_html].inspect
  puts doc.to_html.inspect
end

empty = Nokogiri::HTML4::Document.new
puts empty.to_html.inspect
head = empty.create_element("head")
puts head.to_html.inspect
puts Nokogiri::XML::CDATA.new(empty, "data").to_html.inspect
