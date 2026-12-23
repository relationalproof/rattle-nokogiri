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
