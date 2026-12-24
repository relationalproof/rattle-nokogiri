require "nokogiri"
[
  "", "just text", "2 < 3", "a < b &amp; c", "one <", "<p>1 < 2</p>", "<p>x<br>y</p>", "<b title='a > b'>A &amp; B</b>",
  "<p>a<p>b", "<!--hi--><span>ok</span>", "<input disabled>",
  "<B>一&#x4e8c; &copy;</B>", "<ul><li>red<li>blue</ul>", "<i><b>open",
  "<script>foo & bar</script>", "<p id=a class='red hot'>Hello</p>",
  "<b title='first' title='second'>A</b>", "&amp;lt; &#65; &nbsp;"
].each do |s|
  f = Nokogiri::HTML4.fragment(s)
  puts [f.to_html, f.text, f.children.map(&:type)].inspect
end
f = Nokogiri::HTML4.fragment("<p><b>one</b> and <b>two</b></p>")
puts f.css("p > b").map(&:text).join("/")
puts f.at_xpath(".//b").text

f = Nokogiri::HTML4.fragment("a &amp; b<!--x--><br><b>A &lt; B</b>尾")
s = f.to_html(encoding: "UTF-8")
puts s.inspect
puts s.encoding.name
s.clear
puts f.to_html.inspect
f.at_css("b").content = "a < b > c & d"
puts f.to_html.inspect
puts f.to_html({}).inspect

fragment = Nokogiri::HTML4.fragment("<a title='a &amp; b' class='link'>字</a>")
puts fragment.to_html
a = fragment.children.first
a.attribute("title").value = "x & y"
first = fragment.to_html
first.replace("mutated")
puts fragment.to_html
puts a.to_html
