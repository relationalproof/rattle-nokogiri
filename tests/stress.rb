require "nokogiri"
require "timeout"
Timeout.timeout(60) do
  workers = 4.times.map do |thread|
    Thread.new do
      100.times do |i|
        key = "#{thread}-#{i}"
        doc = Nokogiri.XML("<r><n id='#{key}'/>text</r>")
        raise "lost node" unless doc.at_xpath("//n[@id='#{key}']")["id"] == key
        fragment = Nokogiri::HTML4.fragment("<b>#{key}</b>")
        raise "cross-call result" unless fragment.text == key
      end
    end
  end
  workers.each(&:value)
end

# Exercise both sides of the byte limit, 128 stack entries, and a large
# selection before changing the tree and reading the original snapshot.
text = "a" * (1_048_576 - 7)
raise unless Nokogiri.XML("<r>#{text}</r>").root.content == text
raise unless Nokogiri.XML("<r>" * 128 + "</r>" * 128).xpath("//r").length == 128
doc = Nokogiri.XML("<r>" + "<i/>" * 10_000 + "</r>")
saved = doc.xpath("//i")
saved.first.unlink
raise unless saved.length == 10_000 && doc.xpath("//i").length == 9_999
puts "400 independent threaded iterations and boundary tests"
