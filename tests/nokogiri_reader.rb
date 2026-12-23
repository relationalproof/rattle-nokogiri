require "nokogiri"
require "nokogiri/version"
require "nokogiri/class_resolver"
require "nokogiri/syntax_error"
require "nokogiri/xml"

source = %q{<notes id="7" label="A &amp; B"> <n/><n></n><m>文 &lt; &#x41; &#128578;</m><!--ok--><![CDATA[a<b]]></notes>}
reader = Nokogiri::XML::Reader.new(source)
puts reader.source.equal?(source)
puts reader.node_type
puts reader.empty_element?
reader.each do |node|
  puts [node.equal?(reader), node.node_type, node.depth, node.name, node.value, node.value?,
    node.empty_element?, node.self_closing?, node.attribute_count, node.attributes?,
    node.attributes["id"], node.attribute("label"), node.attribute_at(0)].join("/")
end
puts reader.name.nil?
puts reader.read.nil?
puts reader.errors.empty?
["<a><b></a>", "<a/>b", "<a>&unknown;</a>", '<a b="1" b="2"/>'].each do |bad|
  cursor = Nokogiri::XML::Reader.new(bad)
  begin
    cursor.read
  rescue Nokogiri::XML::SyntaxError => error
    puts error.class.name
    puts cursor.errors.length
  end
end
