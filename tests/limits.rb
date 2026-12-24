require "nokogiri"

def rejects(error = ArgumentError)
  yield
  raise "expected #{error}"
rescue error
  true
end

rejects { Nokogiri::HTML4("<html></html><p>extra</p>") }
rejects { Nokogiri::HTML4("<p>x", encoding: "ISO-8859-1") }
rejects { Nokogiri::HTML4("<p>x", options: 0) }
rejects { Nokogiri::HTML4("x" * 1_048_577) }
rejects { Nokogiri::HTML4.fragment("<p>x", options: 0) }
rejects { Nokogiri::HTML4.fragment("&#0;") }
rejects { Nokogiri::HTML4.fragment("&#xD800;") }
rejects { Nokogiri::HTML4.fragment("&#x110000;") }
rejects { Nokogiri::XML("<r/>", options: 12345) }
rejects { Nokogiri::XML::Reader.new("<r/>", encoding: "UTF-16") }
rejects { Nokogiri::XML::Reader.new("<r/>", options: 12345) }
rejects { Nokogiri::XML("<a/>").root.add_child(Nokogiri::XML("<b/>").root) }
rejects(Nokogiri::XML::SyntaxError) { Nokogiri::XML("<r>" * 129 + "</r>" * 129) }
rejects(Nokogiri::XML::SyntaxError) { Nokogiri::XML("<r>" + "<a/>" * 65535 + "</r>") }
rejects(Nokogiri::XML::SyntaxError) { Nokogiri::XML("<!DOCTYPE r><r/>") }
rejects { RattleNokogiri::Native.axis([0,1], [true,false], [true,true], true) }
rejects { RattleNokogiri::Native.axis([0], [], [true], true) }
rejects { RattleNokogiri::Native.axis([], [], [], true) }
doc = Nokogiri.XML("<r><a/></r>")
rejects { doc.at_css("a").add_child(doc.root) }
rejects(NotImplementedError) { doc.root.to_xml }
rejects(NotImplementedError) { Nokogiri::XML::XPathContext.new(doc).evaluate("//a", Object.new) }
raise if Nokogiri::HTML4("  ").root
raise unless Nokogiri::HTML4("<head><title>X</title></head>").title == "X"
raise unless Nokogiri::HTML4.fragment("&unknown;").to_html == "&amp;unknown;"
[
  "<p:x/>", "<x xmlns:p=''/>", "<x xmlns:xml='urn:other'/>",
  "<x xmlns:p='urn:a' xmlns:q='urn:a' p:a='1' q:a='2'/>",
  "<x xmlns='#{'u' * 1025}'/>"
].each do |source|
  rejects(Nokogiri::XML::SyntaxError) { Nokogiri.XML(source) }
end
puts "adapter limits passed"

# Even below 1 MiB a document can exceed the combined row/attribute budget.
require_relative "workloads"
large = Workloads.catalog(8_000)
raise unless large.bytesize < 1_048_576
begin
  Nokogiri.XML(large)
  raise "accepted over-budget catalog"
rescue Nokogiri::XML::SyntaxError
end

html = Nokogiri::HTML4.fragment("<p id='x'>text</p>")
paragraph = html.children.first
paragraph.add_child(Nokogiri::XML::CDATA.new(html.document, "<unsafe>"))
rejects { html.to_html }
rejects(NotImplementedError) { RattleNokogiri::HTML.write(+"", paragraph.attribute("id")) }

# Late changes to the ordered attribute keys must undergo validation.
["<p:x z:id='1'/>", "<p:x p:id='1' q:id='2'/>", "<p:x xmlns:p=''/>"].each do |last|
  source = "<r xmlns:p='urn:p' xmlns:q='urn:p'>" + "<p:x p:id='1'/>" * 40 + last + "</r>"
  rejects(Nokogiri::XML::SyntaxError) { Nokogiri.XML(source) }
end

# Even after exceeding the index capacity, later key combinations must
# already have passed namespace checks and the full DOM budget still applies.
uri = "urn:" + "s" * 1000
prefix = "<r xmlns='#{uri}'>" + "<i/>" * 30_000
large = Nokogiri.XML(prefix + "</r>")
raise unless large.root.namespace.href == uri && large.instance_variable_get(:@namespace_source)
rejects(Nokogiri::XML::SyntaxError) { Nokogiri.XML(prefix + "<i z:k='1'/></r>") }
rejects(Nokogiri::XML::SyntaxError) { Nokogiri.XML(prefix + "<i/>" * 3_000 + "</r>") }
puts "oversized qualified index retains validation and DOM limits"
