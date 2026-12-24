require "nokogiri"
require "rails-html-sanitizer"

safe = Rails::HTML4::SafeListSanitizer.new
[
  "<p title='a&amp;b'>&amp;amp; &amp;lt; &amp;</p>", "<p>&amp;lt; &lt; &#38;</p>",
  "<ScRiPt>if (x < 4 && x > 1) y++</sCrIPT>",
  "<style>p > b { content: '<'; }</style>",
  "<title>10 < 20 &amp; 30</title>",
  "<textarea>A &amp; B <b>hi</b></textarea>",
  "<textarea>一 &lt; 二</textarea>",
  "<script>a</x>b</SCRIPT ><p>ok</p>",
  "<p>one<div>two</div>", "<p>one<hr>two", "<p>one<ul><li>two</ul>",
  "<B data-ID='Ab'>Z</b>"
].each do |s|
  f = Nokogiri::HTML4.fragment(s)
  puts [f.to_html, f.text, f.children.first.children.map(&:type)].inspect
  puts safe.sanitize(s).inspect
end
