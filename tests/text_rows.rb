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
    "<item>ignore#{fields.join(" <!--gap--> ")}tail</item>"
  end
  doc = Nokogiri.XML("<r>#{items.join}</r>")
  rows = doc.xpath("//item")
  if Nokogiri.uses_libxml?
    puts rows.map { |n| n.element_children.map(&:text) }.inspect
  else
    puts rows.element_text_rows.inspect
  end
end
