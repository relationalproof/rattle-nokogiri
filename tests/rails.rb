require "nokogiri"
require "rails-html-sanitizer"
safe = Rails::HTML4::SafeListSanitizer.new
full = Rails::HTML4::FullSanitizer.new
[
  "<p title='章&amp;節'>茶 &amp;lt; 水</p>", "<p>&amp;&amp;&amp;</p>",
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

article = "<p>" + 64.times.map { |i| "<span><b id='b#{i}'>#{i}</b>!</span>" }.join + "</p>"
puts safe.sanitize(article, tags: %w[p b], attributes: %w[id])
link = Loofah.html4_fragment("<a title='文'>text</a>").children.first
key = +"title"
title = link.attribute(key)
key.replace("other")
puts [title.name, title.value, title.parent.equal?(link)].inspect
title.remove
puts link.to_html

fragment = Loofah.html4_fragment("<p><i>0</i><b>1</b><em>2</em></p>")
para = fragment.children.first
before = para.children
sibling = para.children
before << para
sibling.first.remove
para.add_child(sibling.last)
puts [before.length, sibling.length, para.children.length, fragment.to_html].inspect
puts sibling.map(&:text).inspect

node = Loofah.html4_fragment("<a href='/' title='茶'>go</a>").children.first
snapshot = node.attributes
puts [snapshot.keys, snapshot["title"].equal?(node.attribute("title"))].inspect
snapshot.clear
puts node.attributes.keys.inspect
node.attributes["title"].remove
puts node.attributes.keys.inspect
puts node.children.first.attributes.empty?

fragment = Loofah.html4_fragment("<p title='a' class='b' id='c'>text</p>")
para = fragment.children.first
visited = []
scrubber = Loofah::Scrubber.new(direction: :bottom_up) do |node|
  visited << node.name
  node.attribute_nodes.each { |attr| attr.remove unless attr.name == "id" } if node.element?
  Loofah::Scrubber::CONTINUE
end
fragment.scrub!(scrubber)
puts [visited, para.attributes.keys, fragment.to_html].inspect

["茶 &amp; 水", "&amp;lt;", "&amp;&amp;", "A&lt;B&amp;C&gt;D"].each do |value|
  fragment = Loofah.html4_fragment("<b title='#{value}'>#{value}</b>")
  first = fragment.to_html
  raise unless fragment.to_html == first
  puts [first, fragment.children.first["title"], fragment.children.first.content].inspect
end

fragment = Loofah.html4_fragment("<p><i></i><b></b><br></p>")
para = fragment.children.first
italic, bold, br = para.children.to_a
before = italic.children
separate = bold.children
raise unless before.respond_to?(:scrub!) && separate.respond_to?(:scrub!)
before << br
italic.add_child(bold)
puts [before.map(&:name), separate.length, italic.children.map(&:name), fragment.to_html].inspect
puts [bold.children.empty?, br.children.empty?, italic.children.first.equal?(bold)].inspect

fragment = Loofah.html4_fragment("<div>#{"<i>item</i>" * 20}</div>")
nodes = fragment.children.first.children
slice = nodes[1, 12]
range = nodes[2..5]
puts [slice.respond_to?(:scrub!), slice.document.equal?(nodes.document), slice.length, range.length].inspect
slice << slice.first
slice << nodes.last
puts [slice.length, range.length, nodes.length, slice.last.equal?(nodes.last)].inspect
slice.first.unlink
puts [slice.length, nodes.length, fragment.children.first.children.length, range.first.equal?(nodes[2])].inspect
puts [nodes[20, 0].empty?, nodes[50, 1].nil?, nodes[-2..-1].map(&:text)].inspect

# Traversal must respect custom NodeSet accessors as well as Loofah.
fragment = Loofah.html4_fragment("<i>1</i><b>2</b><em>3</em>")
tracker = Module.new do
  def length
    [super, 2].min
  end

  def [](index)
    super(1 - index)
  end
end
set = fragment.children
set.extend(tracker)
order = []
returned = set.each { |n| order << n.name }
puts [returned.equal?(set), order, set.each.to_a.map(&:name)].inspect
puts set.sum(+"") { |node| node.name }.inspect

nodes = Loofah.html4_fragment("<div>#{"<i>item</i>" * 100}</div>").children.first.children
slice = nodes[1, 80]
slice << nodes[0] << nodes[2] << nodes[0]
puts [slice.length, slice.last.equal?(nodes[0]), nodes.length, slice.respond_to?(:scrub!)].inspect

node = Loofah.html4_fragment("<a href='here' title='茶'>go</a>").children.first
snapshot = node.attributes
title = snapshot.delete("title")
title.node_name.replace("changed")
snapshot.clear
puts [node.attributes.keys, node.attributes["title"].equal?(title), node["title"]].inspect

# Scrub overlapping selections only once and keep both source sets intact.
fragment = Loofah.html4_fragment("<div>" + (0...24).map { |i| "<i>#{i}</i>" }.join + "</div>")
items = fragment.children.first.children
left, right = items[8, 12], items[0, 16]
union = left | right
union << items[10] << items[22]
visits = []
union.scrub!(Loofah::Scrubber.new do |node|
  visits << node.text if node.element?
  Loofah::Scrubber::CONTINUE
end)
puts [visits, left.size, right.size, union.size, union.first.equal?(items[8])].inspect
puts [(items[0, 0] | left).map(&:text), (right | right).length].inspect

# Editing during a scrub must detach the child list even on decorated nodes.
fragment = Loofah.html4_fragment("<p><i>one</i><b>two</b></p>")
parent = fragment.children.first
before = parent.children
fragment.scrub!(Loofah::Scrubber.new do |node|
  node.unlink if node.name == "i"
  Loofah::Scrubber::CONTINUE
end)
puts [before.map(&:text), parent.children.map(&:text), before.last.equal?(parent.children.first)].inspect

# Block formatting must track the tag just written, even when inline
# siblings, text or comments interrupt a run of blocks.
["<div><p>a</p><i>b</i><p>c</p></div>",
 "<div><p>a</p>x<!--note--><p>c</p></div>",
 "<div><hr><p>a<br>b</p><div>c</div></div>"].each do |markup|
  fragment = Loofah.html4_fragment(markup)
  puts fragment.to_html.inspect
  puts fragment.children.first.to_html.inspect
end

# Decorated scalar reads and slices must agree at both ends.
nodes = Loofah.html4_fragment("<b>a</b><i>b</i>").children
puts [nodes[-2].name, nodes[-1].name, nodes[2], nodes[-3], nodes[0, 1].map(&:name),
      nodes[1..].map(&:name), nodes[0].equal?(nodes[0, 1].first)].inspect

# Iteration takes the length once even when a decorated set grows.
fragment = Loofah.html4_fragment("<div><i>a</i><b>b</b></div>")
owner = fragment.children.first
set = owner.children
visits = []
set.each do |node|
  visits << node.name
  set << owner
end
puts [visits, set.map(&:name)].inspect

# Short HTML names can share internal bytes without sharing public strings.
frag = Loofah.html4_fragment("<P><B>茶</B><b>two</b></P>")
first, second = frag.children.first.children.to_a
first.name.replace("x")
puts [first.name, second.name, second.name.encoding.name, frag.to_html].inspect
first.name = "i"
puts [first.name, second.name, frag.to_html].inspect

# Repeated attribute snapshots after the scrubber wraps an attribute.
link = Loofah.html4_fragment("<a title='tea' href='here'>x<b>y</b></a>").children.first
title = link.attribute("title")
attrs = link.attributes
attrs.delete("href")
title.value = "new"
puts [link.attributes.keys, link.attributes["title"].equal?(title), link["title"], link.to_html].inspect

frag = Loofah.html4_fragment("<div><span>only</span></div>")
div = frag.children.first
span = div.children.first
snapshot = span.children
moved = snapshot.first
div.add_child(moved)
empty = span.children
span.add_child(Nokogiri::XML::Text.new("new", span.document))
puts [snapshot.text, moved.parent.equal?(div), empty.length, span.text, frag.to_html].inspect
moved.content = "updated"
puts [snapshot.first.parent&.name, snapshot.text, moved.content, div.text].inspect

frag = Loofah.html4_fragment("<a title='字'>hello</a>")
link = frag.children.first
attr = link.attribute("title")
puts [link, link.children.first, attr].map { |node| node.document.equal?(frag.document) }.inspect
attr.unlink
puts [attr.document.equal?(link.document), attr.parent.nil?, attr.value, link.attribute_nodes.length].inspect
