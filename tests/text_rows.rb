require "nokogiri"

# Preserve row boundaries in the output, including adjacent empty fields.
rng = Random.new(304)
chunks = ["", "字", "a&amp;b", "<!--skip-->", "<![CDATA[<x>]]>", "<b>c<i>d</i></b>"]
64.times do
  items = Array.new(rng.rand(1..12)) do
    fields = Array.new(rng.rand(0..6)) do
      content = Array.new(rng.rand(0..5)) { chunks.sample(random: rng) }.join
      "<field id='x'>#{content}</field>"
    end
    id = ["", " id=''", " id='茶&amp;'"].sample(random: rng)
    "<item#{id}>ignore#{fields.join(" <!--gap--> ")}tail</item>"
  end
  doc = Nokogiri.XML("<r>#{items.join}</r>")
  children = doc.root.element_children
  if Nokogiri.uses_libxml?
    puts children.map { |n| n.element_children.map(&:text) }.inspect
    puts children.map { |n| [n["id"], n.text] }.inspect
  else
    puts children.element_text_rows.inspect
    puts children.attribute_text_rows("id").inspect
  end
  rows = doc.xpath("//item")
  puts rows.map { |n| n.element_children.map(&:text) }.inspect
  if Nokogiri.uses_libxml?
    puts rows.map { |n| n.element_children.map(&:text) }.inspect
  else
    puts rows.element_text_rows.inspect
  end
end

64.times do
  entries = Array.new(12) do |i|
    sku = ["", " sku=''", " sku='茶&amp;#{i}'"].sample(random: rng)
    "<entry#{sku}><name>#{chunks.sample(random: rng)}</name>#{i}</entry>"
  end
  doc = Nokogiri.XML("<r>#{entries.join}</r>")
  selection = doc.xpath("//entry")
  selection[rng.rand(12)].unlink
  if Nokogiri.uses_libxml?
    puts selection.map { |n| [n["sku"], n.text] }.inspect
  else
    puts selection.attribute_text_rows("sku").inspect
  end
end

# A snapshot can outlive an edit through a different traversal. Exercise
# both an untouched projection and a later read with live child identities.
64.times do |i|
  inner = Array.new(5) { |j| "<v>#{i}-#{j}#{chunks.sample(random: rng)}</v>" }
  doc = Nokogiri.XML("<r><item>lead#{inner.join('<!--gap-->')}</item><out/></r>")
  item = doc.at_xpath("//item")
  snapshot = item.element_children
  puts snapshot.map(&:text).inspect if i.even?
  node = doc.xpath("//v")[rng.rand(5)]
  case i % 4
  when 0 then node.unlink
  when 1 then doc.at_xpath("//out").add_child(node)
  when 2 then node.content = "edited 文"
  when 3 then item.add_child(Nokogiri::XML::Node.new("after", doc))
  end
  puts [snapshot.map(&:text), snapshot.include?(node), item.element_children.map(&:text)].inspect
end
