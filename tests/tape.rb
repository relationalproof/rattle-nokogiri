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
