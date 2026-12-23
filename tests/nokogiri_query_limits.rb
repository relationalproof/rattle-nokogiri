# The XPath subset must reject unsupported requests, even on an empty result.
require "nokogiri"
doc = Nokogiri.XML("<r><a/></r>")
["", "/", "//", "//a/", "///a", "//a[", "//a[-1]", "//a[@x=2]", "//a[@x='a']tail",
 "//missing/text()", "/r/..", "//a|", "//a | ./r", "//x:a", "count(//a)"].each do |path|
  begin
    doc.xpath(path)
    raise "accepted invalid or unsupported expression"
  rescue Nokogiri::XML::XPath::SyntaxError
    puts "rejected"
  end
end
begin
  doc.xpath("//y:a", "x" => "urn:example")
  raise "accepted unbound prefix"
rescue Nokogiri::XML::XPath::SyntaxError
  puts "unbound prefix"
end
begin
  doc.xpath("//a", {}, "key" => "value")
  raise "ignored variable binding"
rescue NotImplementedError
  puts "no variables"
end
