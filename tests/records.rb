# Check native bytes against the tree that generated the XML. Walk that
# tree to advance the cursor, never seek to an offset under test.
require_relative "../lib/rattle_nokogiri/native"
Native = RattleNokogiri::Native

def tree(rng, depth)
  name = %w[a b c].sample(random: rng)
  attrs = {}
  attrs["id"] = ["", "é", "7"].sample(random: rng) if rng.rand(2).zero?
  attrs["class"] = ["hi", "this", "x  hi y", "hi hi"].sample(random: rng)
  children = Array.new(rng.rand(1..3)) { tree(rng, depth - 1) } unless depth == 1
  [1, name, attrs, children || [[3, "字", {}, []], [8, "ok", {}, []], [4, "x<y", {}, []]]]
end

def markup(node)
  kind, data, attrs, children = node
  case kind
  when 1
    fields = attrs.map { |k, v| " #{k}='#{v}'" }.join
    "<#{data}#{fields}>#{children.map { |child| markup(child) }.join}</#{data}>"
  when 3 then data
  when 4 then "<![CDATA[#{data}]]>"
  when 8 then "<!--#{data}-->"
  end
end

def check(bytes, cursor, parent, node, elements, positions = nil, paths = nil, ancestors = [])
  positions << cursor if positions
  kind, data, attrs, children = node
  start = cursor
  tag, owner, limit = bytes.unpack("CVV", offset: start)
  raise "wrong type or owner" unless tag == kind && owner == parent
  cursor += 9
  payload = data + "\0"
  if kind == 1
    first = bytes.unpack1("V", offset: cursor)
    cursor += 4
    attrs.each { |k, v| payload << k << "\0" << v << "\0" }
    payload << "\0"
    elements[start] = [data, attrs]
    raise "wrong first child" unless cursor + payload.bytesize == first
  end
  raise "payload" unless bytes.byteslice(cursor, payload.bytesize) == payload.b
  cursor += payload.bytesize
  names = ancestors + [data]
  content = cursor
  expected = []
  children.each do |child|
    at = cursor
    cursor = check(bytes, at, start, child, elements, positions, paths, names)
    next unless child[0] == 1
    # Derive the packed slots from the source tree, including both NULs.
    child_content = at + 15 + child[1].bytesize + child[2].sum { |k, v| k.bytesize + v.bytesize + 2 }
    expected << (at | (child_content << 20) | (cursor << 40))
  end
  if kind == 1
    paths[start] = [names, start | (content << 20) | (cursor << 40)] if paths
    raise "wrong sibling sequence" unless Native.siblings(bytes, first, cursor) == expected
    raise "wrong sibling count" unless Native.siblings(bytes, first, cursor, count_only: true) == expected.length
  end
  raise "wrong subtree end" unless cursor == limit
  cursor
end

rng = Random.new(983)
queries = [["*", "", "", 0], ["b", "", "", 0], ["*", "id", "", 1],
           ["a", "id", "", 2], ["*", "id", "é", 2], ["*", "class", "hi", 3]]
128.times do |i|
  root = i.zero? ? [1, "empty", {}, []] : tree(rng, 1 + rng.rand(5))
  bytes = Native.tape(markup(root), document: true)
  elements = {}
  raise unless bytes.frozen? && bytes.getbyte(0).zero?
  paths = {}
  raise unless check(bytes, 1, 0, root, elements, nil, paths) == bytes.bytesize
  [%w[*], %w[* *], %w[* b *], %w[* * * *], %w[* * a * c], %w[* * * * * *]].each do |steps|
    expected = paths.sort.filter_map do |_, (names, packed)|
      packed if names.size == steps.size && steps.each_index.all? { |j| steps[j] == "*" || steps[j] == names[j] }
    end
    raise "offset path #{i} #{steps}" unless Native.path_find(bytes, steps.join("\0")) == expected.map { |word| word & 0xfffff }
    raise "packed path #{i} #{steps}" unless Native.path_rows(bytes, steps.join("\0")) == expected
  end
  queries.each do |name, key, value, mode|
    expected = elements.filter_map do |start, (tag, attrs)|
      next unless name == "*" || tag == name
      hit = case mode
            when 0 then true
            when 1 then attrs.key?(key)
            when 2 then attrs[key] == value
            when 3 then attrs[key]&.split&.include?(value)
            end
      start if hit
    end
    raise "query #{i} #{name} #{mode}" unless Native.find(bytes, name, key, value, mode) == expected
  end
end
puts "128 DOM layouts and #{128 * queries.length} direct offset queries plus 768 paths in both layouts"

# Truncate one element at every byte inside its header, name and attributes.
# A sentinel alone represents an empty stream and is not a partial record.
one = Native.tape("<el id='文' alt=''/>", document: true)
(2...one.bytesize).each do |size|
  begin
    Native.find(one.byteslice(0, size), "*", "", "", 0)
    raise "accepted incomplete record at byte #{size}"
  rescue ArgumentError
  end
end
puts "rejected #{one.bytesize - 2} partial records"

["\0\1", one.dup.tap { |s| s[6, 4] = [1].pack("V") },
 one.dup.tap { |s| s[10, 4] = [0].pack("V") }].each do |invalid|
  begin
    Native.path_find(invalid, "el")
    raise "invalid path bounds accepted"
  rescue ArgumentError
  end
end
raise unless Native.path_find(one, (["*"] * 129).join("\0")).empty?
puts "bounded child-path jumps"

128.times do |trial|
  hits = (1..128).select { rng.rand(2).zero? }
  cuts = Array.new(trial % 12) do
    first = rng.rand(1..128)
    [first, first + rng.rand(1..32)]
  end.sort
  expected = hits.reject { |hit| cuts.any? { |a, b| hit >= a && hit < b } }
  raise "cut union #{trial}" unless Native.exclude(hits, cuts.flatten.pack("V*")) == expected
end
puts "128 ordered offset sets filtered by interval unions"

source = "<r xmlns='urn:a' xmlns:x='urn:b'><i id='文'/><x:i x:id='文'/>" \
         "<g xmlns:x='urn:a'><x:i x:id=''/></g><i xmlns=''/></r>"
tape = Native.tape(source, document: true)
raise unless tape.getbyte(-1) == 255
base = tape.unpack1("V", offset: tape.bytesize - 5)
index = tape.byteslice(base, tape.bytesize - base - 5)
table = tape.unpack1("V", offset: base - 5)
positions = tape.byteslice(table, base - 5 - table)
body = tape.byteslice(0, table)
filters = [["", "", "", ""]] + ["", "urn:a", "urn:b"].product(["id"], ["", "文"], ["present", "equal"])
cases = %w[urn:a urn:b urn:c].product(%w[* i g], filters)
cases.each do |uri, local, filter|
  query = [uri, local, *filter].join("\0")
  expected = Native.ns_find(source, query, 20, false)
  pairs = expected.map do |id|
    offset = positions.unpack1("V", offset: 4 * id)
    parent, finish, child = body.unpack("V3", offset: offset + 1)
    span = finish == child && finish - offset < 256 ? finish - offset : 0
    offset | (span << 24) | (parent << 32)
  end
  raise "wrong qualified offset or parent" unless Native.located_ns(index, query, positions, body) == pairs
  raise "index mismatch #{query.inspect}" unless Native.ns_find(index, query, 20, true) == expected
end
query = ["urn:a", "*", "", "", "", ""].join("\0")
[[positions.chop, body], [positions, body.chop], ["", body], [positions, body.dup.tap { |b| b.setbyte(1, 3) }],
 [positions, body.dup.tap { |b| b[2, 4] = [1].pack("V") }]].each do |rows, bytes|
  begin
    Native.located_ns(index, query, rows, bytes)
    raise "accepted invalid location"
  rescue ArgumentError
  end
end
puts "#{cases.size} indexed queries agree with namespace resolution"

# An indexed location must agree with the owner in the selected header.
query = ["urn:a", "i", "", "", "", ""].join("\0")
hits = Native.located_ns(index, query, positions, body)
raise unless hits.size == 2
result = Native.parent_fields(body, hits, "id", "id")
raise unless result.first & 0xffff_ffff == 0 && body.unpack1("Z*", offset: result.first >> 32).b == "文".b
[ [body, [0]], [body, [hits.first ^ (1 << 32)]], [body.byteslice(0, 10), hits] ].each do |bytes, invalid|
  begin
    Native.parent_fields(bytes, invalid, "id", "id")
    raise "accepted inconsistent parent locations"
  rescue ArgumentError
  end
end
puts "native parent field offsets agree with XML locations and reject inconsistent owners"

[[1, one.bytesize], [1, one.bytesize + 1], [2, 1]].each do |pair|
  begin
    Native.text_rows(one, pair.pack("V*"), 1)
    raise "accepted short output or invalid row bounds"
  rescue ArgumentError
  end
end

[[1, 0, 0], [14, one.bytesize, one.bytesize], [14, one.bytesize, one.bytesize + 1]].each do |triple|
  begin
    Native.attribute_text(one, triple.pack("V*"), "id", 1)
    raise "accepted invalid attribute range or short output"
  rescue ArgumentError
  end
end

# Derive all ordinals by walking the source tree, including non-elements.
128.times do |i|
  root = tree(rng, 1 + rng.rand(5))
  root[2]["xmlns"] = "urn:tree"
  tape = Native.tape(markup(root), document: true)
  if tape.getbyte(-1) == 255
    tape = tape.byteslice(0, tape.unpack1("V", offset: tape.bytesize - 5))
  end
  raise unless tape.getbyte(-1) == 253
  base = tape.unpack1("V", offset: tape.bytesize - 5)
  expected = []
  raise unless check(tape, 1, 0, root, {}, expected) == base
  actual = tape.byteslice(base, tape.bytesize - base - 5)
  raise "ordinal table #{i}" unless actual == expected.pack("V*")
end
puts "128 namespace ordinal tables including text, comments and CDATA"

entry = [7].pack("V") + "urn:x\0tag\0id\0\0v\0\0"
query = ["urn:x", "tag", "", "id", "v", "equal"].join("\0")
raise unless Native.ns_find(entry, query, 8, true) == [7]
(1...entry.bytesize).each do |n|
  begin
    Native.ns_find(entry.byteslice(0, n), query, 8, true)
    raise "accepted incomplete index entry at byte #{n}"
  rescue ArgumentError
  end
end
puts "all partial qualified index entries rejected"

# The row contains both a multi-byte character and an empty last field.
mixed = Native.tape("<r>skip<a>茶<b><![CDATA[B]]></b><!--x--></a><c/></r>", document: true)
finish, child = mixed.unpack("VV", offset: 6)
range = [child, finish].pack("V*")
expected = [["茶B", ""]]
size = "茶B".bytesize + 3 # two field separators and a row terminator
raise unless Native.text_rows(mixed, range, size) == expected
size.times do |capacity|
  begin
    Native.text_rows(mixed, range, capacity)
    raise "accepted short batch output #{capacity}"
  rescue ArgumentError
  end
end
raise unless Native.texts(mixed, range, "skip茶B".bytesize) == "skip茶B"
puts "exact fit and every shorter batch capacity"

# Reuse ordered keys across different parents and distinct values. Compare
# the emitted index with resolving every row of the original source.
64.times do |round|
  nodes = Array.new(48) do |i|
    fields = ["p:k='#{i}'", "id='v#{i}'", "xml:lang='zh'"].rotate(i % 3)
    "<g><!--#{i}--><p:x #{fields.join(' ')}>字</p:x></g>"
  end
  nodes[22] = "<g xmlns:p='urn:q'><p:x p:k='22'/></g>" if round.odd?
  source = "<r xmlns='urn:r' xmlns:p='urn:p' id='root'>#{nodes.join}</r>"
  tape = Native.tape(source, document: true)
  raise unless tape.getbyte(-1) == 255
  base = tape.unpack1("V", offset: tape.bytesize - 5)
  index = tape.byteslice(base, tape.bytesize - base - 5)
  [["urn:p", "x", "urn:p", "k", (round % 48).to_s, "equal"],
   ["urn:q", "*", "urn:q", "k", "", "present"],
   ["urn:r", "r", "", "id", "root", "equal"]].each do |fields|
    query = fields.join("\0")
    expected = Native.ns_find(source, query, 256, false)
    raise "scope mismatch #{round}" unless Native.ns_find(index, query, 256, true) == expected
  end
end
puts "192 repeated and shadowed qualified searches agree with full resolution"

# A rejected suffix must never expose matches from a valid prefix.
query = ["urn:x", "tag", "", "id", "v", "equal"].join("\0")
hits = [5, 19, 90].map { |id| [id].pack("V") + "urn:x\0tag\0id\0\0v\0\0" }.join
raise unless Native.ns_find(hits, query, 3, true) == [5, 19, 90]
[[hits, 2], [hits + "\x01", 4]].each do |data, capacity|
  begin
    Native.ns_find(data, query, capacity, true)
    raise "partial namespace results escaped"
  rescue ArgumentError
  end
end
puts "qualified search rejects short destinations and malformed suffixes"

# Qualifying an attribute does not require decoding the owner's local name.
# A prefixed element or even a late nested declaration changes the scope flag.
["<g p:id='a'/>", "<p:g/>", "<g xmlns:p='urn:b'/>"].each_with_index do |last, i|
  source = "<r xmlns:p='urn:a'>#{'<g/>' * 40}#{last}</r>"
  tape = Native.tape(source, document: true)
  raise unless tape.getbyte(-1) == 255
  base = tape.unpack1("V", offset: tape.bytesize - 5)
  raise unless tape.getbyte(base - 1) == (i.zero? ? 253 : 254)
end
puts "scope flags distinguish attribute prefixes, element prefixes and late declarations"

siblings = Native.tape("<r>字<!--c--><a><b/></a><![CDATA[!]]><c/></r>", document: true)
limit, first = siblings.unpack("VV", offset: 6)
a = siblings.unpack1("V", offset: siblings.unpack1("V", offset: first + 5) + 5)
a_end, a_child = siblings.unpack("VV", offset: a + 5)
c = siblings.unpack1("V", offset: a_end + 5)
packed = Native.siblings(siblings, first, limit)
raise unless packed == [a | (a_child << 20) | (a_end << 40), c | (limit << 20) | (limit << 40)]
raise unless Native.siblings(siblings, first, first).empty?
[[siblings, first, limit - 1], [siblings, first, 1 << 20], [siblings, 0, limit],
 [siblings.dup.tap { |s| s.setbyte(first, 9) }, first, limit],
 [siblings.dup.tap { |s| s[a + 9, 4] = [a].pack("V") }, first, limit]].each do |args|
  begin
    Native.siblings(*args)
    raise "accepted invalid sibling stream"
  rescue ArgumentError
  end
end
puts "direct sibling records exclude nested children and reject invalid bounds"

path = "r\0*"
hits = Native.path_find(siblings, path)
raise unless Native.path_rows(siblings, path) == packed && hits == [a, c]
begin
  Native.path_rows(siblings.byteslice(0, limit - 1), path)
  raise "accepted truncated packed path"
rescue ArgumentError
end
puts "packed path rows match direct sibling words and reject truncation"

# Make the encoder close every possible number of descendant frames in
# one step, both before a sibling and before EOF. Parent ordinals count
# non-elements too, and cannot be used as byte offsets.
(1..127).each do |depth|
  branch = [1, "leaf", {}, []]
  (depth - 1).times { branch = [1, "n", {}, [branch]] }
  root = [1, "r", {}, [[8, "note", {}, []], branch, [3, "茶", {}, []],
                        [1, "sibling", {}, []], branch]]
  bytes = Native.tape(markup(root), document: true)
  raise "unwind at depth #{depth}" unless check(bytes, 1, 0, root, {}) == bytes.bytesize
end
puts "127 ancestor depths checked before mixed siblings and at EOF"
