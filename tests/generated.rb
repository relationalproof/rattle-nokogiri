require "nokogiri"
require "rails-html-sanitizer"

random = Random.new(104729)
def tree(random, depth, next_id)
  tag = %w[a b c].sample(random: random)
  id = next_id.next
  klass = ["one", "two", "two one", "none"].sample(random: random)
  text = ["文", "ok", "a &amp; b", "&#65;", "&lt;...&gt;"].sample(random: random)
  children = depth.zero? ? "" : Array.new(random.rand(4)) { tree(random, depth - 1, next_id) }.join
  "<#{tag} id='#{id}' class='#{klass}'>#{text}#{children}</#{tag}>"
end

cleaner = Rails::HTML4::SafeListSanitizer.new
128.times do
  markup = tree(random, 4, 1.step)
  doc = Nokogiri.XML(markup) { |c| c.strict }
  puts [doc.root.content, doc.css("a .one").map { |n| n["id"] },
        doc.xpath("//b[1] | //c[last()]").map { |n| n["id"] }].inspect
  html = Array.new(random.rand(1..6)) do
    tag = %w[b i strong em span].sample(random: random)
    text = ["一", "two", "&amp;", "&copy;", "&#65;"].sample(random: random)
    "<#{tag} class='k'>#{text}</#{tag}>"
  end.join
  puts [Nokogiri::HTML4.fragment(html).to_html, cleaner.sanitize(html, tags: %w[b strong])].inspect
end
