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

# Each incomplete production must fail before evaluating the path.
[".item", "//a[@id", "//a[@]", "//a[starts-with(@id)]",
 "//a[contains(concat(' ',normalize-space(@class),' '),' ')]"].each do |path|
  rejects(Nokogiri::XML::XPath::SyntaxError) { doc.xpath(path) }
end
rejects { Nokogiri::XML("<a/>", encoding: "ISO-8859-1") }
rejects { RattleNokogiri::Native.exclude([1], "x") }
rejects { RattleNokogiri::Native.texts("x", [1, 9].pack("V2"), 8) }

html_doc = Nokogiri::HTML4::Document.new
rejects(NotImplementedError) { Nokogiri::HTML4::DocumentFragment.new(html_doc, "", context: paragraph) }
opts = Nokogiri::XML::ParseOptions.new(Nokogiri::XML::ParseOptions::DEFAULT_HTML)
received = nil
frag = Nokogiri::HTML4::DocumentFragment.new(html_doc, "<b>ok</b>", options: opts) { |options| received = options }
raise unless received.equal?(opts) && frag.to_html == "<b>ok</b>"
rejects { frag.children.first.to_html(encoding: "ISO-8859-1") }
reader = Nokogiri::XML::Reader.new("<a/>")
raise unless reader.depth.zero? && reader.attribute_hash.empty? && reader.read && !reader.read
raise unless reader.depth.zero? && reader.attribute_hash.empty?
puts "incomplete predicates, fragment options, reader boundaries and malformed native ranges"

rejects { Class.new(Nokogiri::XML::Document).read_memory("<a/>", nil, nil, 0) }
rejects(Nokogiri::XML::SyntaxError) { Nokogiri::XML::Reader.new("<p:a xmlns:p='urn:a'/>").read }

# Mutations may introduce invalid names even when the original HTML parsed.
node = Nokogiri::HTML4.fragment("<p>ok</p>").children.first
node.name = "not valid"
rejects { node.to_html }
node.name = "p"
node["bad key"] = "value"
rejects { node.to_html }
comment = Nokogiri::XML::Comment.new(node.document, "bad--comment")
rejects { comment.to_html }
puts "unsupported document subclasses, qualified reader events and invalid HTML output"

# An edited tree can exceed the parser budget. Include the document and root
# in the count, then exceed the snapshot limit by one node.
doc = Nokogiri.XML("<r/>")
root = doc.root
65_534.times { root.add_child(Nokogiri::XML::Node.new("a", doc)) }
raise unless doc.xpath("//a[1]").length == 1
root.add_child(Nokogiri::XML::Node.new("a", doc))
begin
  doc.xpath("//a[1]")
  raise "accepted oversized XPath snapshot"
rescue ArgumentError => e
  raise unless e.message == "XPath tree too large"
end
puts "XPath snapshot bounds apply after edits"

# Re-entry must fail before any extension or API definitions are replaced.
rejects(LoadError) { load File.expand_path("../lib/rattle_nokogiri.rb", __dir__) }
raise if Nokogiri.uses_libxml?
puts "adapter refuses to load over an initialized Nokogiri"

# An unexpected internal event or operator must fail explicitly.
fragment = Nokogiri::HTML4.fragment("")
rejects { fragment.send(:unpack_html, "\x09unknown\0".b) }
raise unless fragment.children.empty?
node = Nokogiri.XML("<r k='v'/>").root
context = Nokogiri::XML::XPathContext.new(node)
rejects(Nokogiri::XML::XPath::SyntaxError) { context.send(:matches_field, node, :unknown, "k", "v") }
puts "unknown HTML events and XPath field operations are rejected"

# Apply the byte cap only to declarations, including late rebinding.
uri = "u" * 1024
doc = Nokogiri.XML("<r xmlns:p='#{uri}'><p:a k='#{uri}x'/></r>")
child = doc.root.element_children.first
raise unless child.namespace.href == uri && child["k"].bytesize == 1025
["<r xmlns='#{uri}x'/>", "<r>#{'<a/>' * 40}<a xmlns:p='#{uri}x'/></r>"].each do |xml|
  rejects(Nokogiri::XML::SyntaxError) { Nokogiri.XML(xml) }
end
puts "namespace declaration size checks include late declarations and exclude ordinary values"
