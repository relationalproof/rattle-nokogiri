require_relative "../lib/rattle_nokogiri/native"
def tape(input)
  RattleNokogiri::Native.tape(input)
end
raise unless tape("") == ""
raise unless tape("<B X='a>b'>hi") == "\1b\0x\0a>b\0\0\3hi\0\17\0"
raise unless tape("<br>") == "\1br\0\0\17\0"
raise unless tape("<!--a-->") == "\10a\0"
raise unless tape("<b>" * 128).bytesize == 128 * 6
["<b>" * 129, "<b x='>", "<a x=>", "<svg>", "<script>one < two", "<style>p</x>", "<!--", "\0", "\xff", "a" * 1_048_577].each do |bad|
  begin
    tape(bad)
    raise "unexpected acceptance #{bad[0,16].inspect}"
  rescue ArgumentError
  end
end
puts "HTML event tape and limits passed"

# Opening, closing and attribute names choose their storage independently.
[
  ["<DIV Id='X'><p DaTa-A='AZ'>Tea</P></div>", "<div id='X'><p data-a='AZ'>Tea</p></div>"],
  ["<UL><Li disabled>1<li CHECKED>2</ul>", "<ul><li disabled>1<li checked>2</ul>"],
  ["<Script>if (a < b) x='A'</sCrIPt><STYLE>p{}</style>", "<script>if (a < b) x='A'</script><style>p{}</style>"],
  ["<p><STRONG>t</strong><Div>z</DIV>", "<p><strong>t</strong><div>z</div>"]
].each { |mixed, lower| raise unless tape(mixed) == tape(lower) }
%w[a z].each do |letter|
  name = "data-" + letter * 123
  raise unless tape("<#{name} #{name.upcase}='Aa'></#{name.upcase}>") == tape("<#{name} #{name}='Aa'></#{name}>")
end
puts "borrowed and folded HTML names agree across attributes, raw text and implicit closes"
