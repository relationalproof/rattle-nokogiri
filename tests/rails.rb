require "nokogiri"
require "rails-html-sanitizer"
safe = Rails::HTML4::SafeListSanitizer.new
full = Rails::HTML4::FullSanitizer.new
[
  "", "text &amp; more", "<p><b>note</b> <em>A &amp; B</em></p>",
  "<div id='foo'><strong>one</strong><i>two</i></div>",
  "<p class='x'>a<br>b</p>", "<!--hi--><span>ok</span>",
  "<a href='https://example.org/' title='A &amp; B'>go</a>",
  "<script>foo & bar</script>", "<input disabled>", "<ul><li>甲<li>乙</ul>"
].each do |s|
  puts safe.sanitize(s).inspect
  puts safe.sanitize(s, tags: %w[p b a], attributes: %w[title]).inspect
  puts full.sanitize(s).inspect
end
puts Loofah.html4_fragment("<p><b>one</b> two</p>").scrub!(:strip).to_s

fragment = Loofah.html4_fragment("<b data-x='1'>a</b><i>文</i><!--ok-->")
italic = fragment.at_css("i")
puts italic.attribute_nodes.empty?
italic["title"] = "a & b"
puts fragment.to_html
text = italic.children.first
puts text.children.respond_to?(:scrub!)
puts text.children.empty?

["plain", "&quot;", "&quot;&apos;"].each do |title|
  markup = "<p title='#{title}'>茶 &amp; &lt; &gt; &quot; &nbsp; &#x41; &amp;lt;</p>"
  puts safe.sanitize(markup, tags: %w[p], attributes: %w[title]).inspect
end
