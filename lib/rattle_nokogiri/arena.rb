# frozen_string_literal: true
module RattleNokogiri
  # Byte offsets are relative to an immutable, fully validated document.
  # Use a binary String for byte indexing even when text contains UTF-8.
  class Arena
    TYPES = {
      3 => [Nokogiri::XML::Text, "text"],
      4 => [Nokogiri::XML::CDATA, "#cdata-section"],
      8 => [Nokogiri::XML::Comment, "comment"]
    }.freeze

    def initialize(doc, bytes, scope = nil, root_scope = false)
      @root_scope = root_scope
      @scope = scope
      @document = doc
      @bytes = bytes
      # Offsets are bounded by the tape size and always immediate Integers.
      @nodes = {}.compare_by_identity
      @nodes[0] = doc
    end

    attr_reader :shared_scope, :shared_namespace

    # Query cache entries hold the original packed namespace or path
    # offsets. Independent NodeSets can index them or detach on mutation.
    class PackedResults
      attr_reader :rows

      def initialize(arena, rows)
        @arena = arena
        @rows = rows.freeze
      end

      def original_count
        @rows.length
      end
    end

    class Locations < PackedResults
      def indexed_child(index)
        pair = @rows[index]
        @arena.located_element(pair, true) if pair
      end

      def original_elements
        @expanded ||= @arena.expand_locations(@rows.dup).freeze
      end
    end

    def located(index, query, positions)
      pairs = Native.located_ns(index, query, positions, @bytes)
      if pairs.size >= 16 && @shared_scope && !@document.instance_variable_get(:@decorators)
        return Locations.new(self, pairs)
      end
      expand_locations(pairs)
    end

    def expand_locations(pairs)
      # Shared bindings need no ancestor walk. Retain a parent offset for
      # hits until navigation or an edit needs the actual owner.
      defer = @shared_scope && !@document.instance_variable_get(:@decorators)
      pairs.map! { |pair| located_element(pair, defer) }
    end

    def located_element(pair, defer)
      offset = pair & 0xff_ffff
      @nodes[offset] ||= begin
        parent = pair >> 32
        owner = defer ? parent : node(parent)
        # A zero span covers both nonempty and oversized elements.
        span = (pair >> 24) & 255
        if span.zero?
          bounds = @bytes.unpack1("Q<", offset: offset + 5)
          element(offset, owner, bounds >> 32, bounds & 0xffff_ffff)
        else
          element(offset, owner, offset + span, offset + span)
        end
      end
    end

    # Shared-scope hits can only have an element or the cached document
    # as parent. Keep its own ancestors lazy until the next navigation.
    # A negative reference points back at the child record. Decode its
    # parent word only if navigation actually continues up another level.
    def parent_at(offset)
      offset = word(1 - offset) if offset < 0
      @nodes[offset] ||= begin
        return node(offset) if @document.instance_variable_get(:@decorators)
        bounds = @bytes.unpack1("Q<", offset: offset + 5)
        element(offset, -offset, bounds >> 32, bounds & 0xffff_ffff)
      end
    end

    def resolve_rows(indices, positions)
      indices.map! do |i|
        offset = positions.unpack1("V", offset: i * 4)
        raise IndexError, "missing namespace row" unless offset
        node(offset)
      end
    end

    MODES = {nil => 0, present: 1, equal: 2, word: 3}.freeze

    def exclude(first, limit)
      (@cuts ||= {})[first] = limit
      @sorted_cuts = @packed_cuts = nil
      self
    end

    def changed(offset, node)
      (@changes ||= {})[offset] = node
      self
    end

    def lookup(name, filters)
      return unless name.is_a?(String) && filters.length <= 1
      op, key, expected = filters.first
      mode = MODES[op]
      return unless mode && !key.is_a?(Array)
      single = !@changes && @cuts && @cuts.size == 1 && @cuts.first
      removed = single && (single[0]...single[1])
      offsets = Native.find(@bytes, name, key.to_s, expected.to_s, mode, removed)
      if @changes
        # Replace old decisions at changed offsets before removing cuts.
        offsets.reject! { |offset| @changes.key?(offset) }
        @changes.each { |offset, node| offsets << offset if yield(node) }
        offsets.sort!
      end
      if @cuts && !single && !offsets.empty?
        @packed_cuts ||= @cuts.sort.flatten.pack("V*").freeze
        offsets = Native.exclude(offsets, @packed_cuts)
      end
      offsets.map! { |offset| node(offset) }
    end

    # Child-only paths select disjoint subtrees at the same depth. A hit
    # packs its record, first child and end in three 20-bit fields.
    class PathRows < PackedResults
      def indexed_child(index)
        word = @rows[index]
        @arena.send(:node, word & 0xfffff) if word
      end

      def original_elements
        @expanded ||= @arena.expand_path(@rows.dup).freeze
      end
    end

    def path(steps)
      names = steps.map { |_, name, _| name }
      return [] unless names.all? { |name| name.is_a?(String) }
      path = names.join("\0")
      unless @bytes.bytesize.between?(16_384, (1 << 20) - 1)
        return Native.path_find(@bytes, path).map! { |offset| node(offset) }
      end
      rows = Native.path_rows(@bytes, path)
      return PathRows.new(self, rows) if rows.length >= 16 && !@document.instance_variable_get(:@decorators)
      expand_path(rows)
    end

    def expand_path(rows)
      # Equal-depth hits with no intervening record share a parent. A gap
      # can contain an unmatched sibling or the header of another parent.
      previous = owner = nil
      rows.map! do |packed|
        offset = packed & 0xfffff
        owner = node(word(offset + 1)) unless previous == offset
        previous = packed >> 40
        @nodes[offset] ||= element(offset, owner, (packed >> 20) & 0xfffff, previous)
      end
    end

    def child_count(start, limit)
      Native.siblings(@bytes, start, limit, count_only: true)
    end

    def sibling_rows(start, limit)
      Native.siblings(@bytes, start, limit)
    end

    def indexed_element(owner, packed)
      offset = packed & 0xfffff
      @nodes[offset] ||= element(offset, owner, (packed >> 20) & 0xfffff, packed >> 40)
    end

    def children(start, limit, owner, elements_only = false)
      mixed = false
      if elements_only && limit < (1 << 20) && limit - start >= 4096
        packed_rows = owner.instance_variable_get(:@sibling_rows) || Native.siblings(@bytes, start, limit)
        owner.instance_variable_set(:@sibling_rows, nil)
        list = packed_rows.map! do |packed|
          offset = packed & 0xfffff
          mixed = true if offset != start
          start = packed >> 40
          @nodes[offset] ||= element(offset, owner, (packed >> 20) & 0xfffff, start)
        end
        owner.instance_variable_set(:@mixed_children, true) if mixed || start != limit
        return list
      end
      list = []
      while start < limit
        if @bytes.getbyte(start) == 1
          # Adjacent 32-bit words fit in a CRuby immediate under the input cap.
          bounds = @bytes.unpack1("Q<", offset: start + 5)
          finish = bounds & 0xffff_ffff
          list << (@nodes[start] ||= element(start, owner, bounds >> 32, finish))
        else
          mixed = true
          finish = word(start + 5)
          list << (@nodes[start] ||= character(start, owner, finish)) unless elements_only
        end
        start = finish
      end
      owner.instance_variable_set(:@mixed_children, true) if elements_only && mixed
      list
    end

    # A prior lookup may have installed a singleton reader on any hit.
    # Revert to normal iteration before calling a customized method.
    def projected_texts(hits)
      qualified = Locations === hits
      mask = qualified ? 0xff_ffff : 0xfffff
      hits.rows.map do |word|
        offset = word & mask
        return if @nodes[offset]
        if qualified
          next +"" unless (word & 0xff00_0000).zero?
          bounds = @bytes.unpack1("Q<", offset: offset + 5)
          text(bounds >> 32, bounds & 0xffff_ffff, true)
        else
          text((word >> 20) & 0xfffff, word >> 40, true)
        end
      end
    end

    # Existing wrappers may have custom text methods. Let ordinary
    # iteration dispatch to them before invoking any user code.
    def child_texts(start, limit)
      # With just the document and its root cached, no child can have
      # a singleton override. Use one checked native walk for a wide row.
      if limit - start >= 4096 && @nodes.size == 2
        return Native.text_rows(@bytes, [start, limit].pack("V2"), limit - start + 1).first
      end
      values = []
      while start < limit
        if @bytes.getbyte(start) == 1
          return if @nodes[start]
          bounds = @bytes.unpack1("Q<", offset: start + 5)
          start = bounds & 0xffff_ffff
          values << text(bounds >> 32, start)
        else
          start = word(start + 5)
        end
      end
      values
    end

    # Avoid creating a Text wrapper just to read a single text-only child.
    def text(start, limit, pristine = false)
      return +"" if start == limit
      kind = @bytes.getbyte(start)
      if kind == 3 || kind == 4
        size = limit - start
        # Both boundaries lie in this validated range. Below 256 bytes
        # comparing the low byte is exact even across a multiple of 256.
        single = size < 256 ? @bytes.getbyte(start + 5) == (limit & 255) : @bytes.unpack1("V", offset: start + 5) == limit
        return (@utf8 || utf8).byteslice(start + 9, size - 10) if single
      end
      # Packed projections check the original arena and decorators once.
      unless pristine
        return unless @document.send(:search_arena).equal?(self)
        return if @document.instance_variable_get(:@decorators) || (@cuts && cut_inside?(start, limit))
      end
      # Amortize the native call over large mixed subtrees only.
      if limit - start >= 4096
        return Native.texts(@bytes, [start, limit].pack("V2"), limit - start)
      end
      # Read the immutable preorder stream without allocating child
      # wrappers. Descend through elements and skip comments.
      buffer = "".b
      while start < limit
        kind = @bytes.getbyte(start)
        if kind == 1
          start = @bytes.unpack1("V", offset: start + 9)
        else
          finish = @bytes.unpack1("V", offset: start + 5)
          if kind == 3 || kind == 4
            buffer.bytesplice(buffer.bytesize, 0, @bytes, start + 9, finish - start - 10)
          end
          start = finish
        end
      end
      buffer.force_encoding(Encoding::UTF_8)
    end

    # A pending child or path snapshot already describes an ordered
    # sequence of disjoint subtrees. Reuse the checked sibling walker
    # until an edit or a full-width offset requires the wrapper path.
    def child_rows(owner, key = nil, join: false)
      if PathRows === owner
        rows = owner.rows
        capacity = (rows.last >> 40) - (rows.first & 0xfffff)
      else
        start = owner.instance_variable_get(:@start)
        limit = owner.instance_variable_get(:@limit)
        return if limit >= (1 << 20)
        rows = owner.instance_variable_get(:@sibling_rows) || Native.siblings(@bytes, start, limit)
        capacity = limit - start
      end
      ranges = []
      rows.each do |word|
        ranges << ((word & 0xfffff) + 13) if key
        ranges << ((word >> 20) & 0xfffff) << (word >> 40)
      end
      # A singleton uses the public inner_text reader. Keep its dispatch
      # even when the wrapper already has a singleton method.
      return if join && ranges.length <= 2
      packed = ranges.pack("V*")
      return Native.texts(@bytes, packed, capacity) if join
      return Native.attribute_text(@bytes, packed, key, capacity) if key
      Native.text_rows(@bytes, packed, capacity)
    end

    def joined_text(nodes, rows: false)
      ranges = []
      previous = 1
      capacity = 0
      nodes.each do |node|
        return unless node.instance_variable_get(:@storage).equal?(self)
        start = node.instance_variable_get(:@start)
        limit = node.instance_variable_get(:@limit)
        return if start < previous
        ranges << start << limit
        capacity += limit - start
        previous = limit
      end
      packed = ranges.pack("V*")
      return Native.text_rows(@bytes, packed, capacity + nodes.length) if rows
      Native.texts(@bytes, packed, capacity)
    end

    # Removing a whole selected node preserves its own contents. Removing a
    # descendant changes the text, so defer to the live tree in that case.
    def attribute_text(nodes, key)
      return if @changes
      ranges = []
      previous = 1
      capacity = 0
      nodes.each do |node|
        return unless node.instance_variable_get(:@storage).equal?(self)
        record = node.instance_variable_get(:@record)
        start = node.instance_variable_get(:@start)
        limit = node.instance_variable_get(:@limit)
        return if record < previous
        return if @cuts && cut_inside?(start, limit)
        ranges << record << start << limit
        capacity += limit - record
        previous = limit
      end
      Native.attribute_text(@bytes, ranges.pack("V*"), key, capacity)
    end

    # The indexed parent is an element unless its offset is the document
    # sentinel. Root declarations and already wrapped owners use public reads.
    def parent_attributes(nodes, key, local, uri)
      return unless @shared_scope && !local.include?(":")
      prefix = nil
      @shared_scope.each do |name, ns|
        next unless name && ns.href == uri
        return if prefix
        prefix = name
      end
      return unless prefix
      qualified = "#{prefix}:#{local}"
      if Locations === nodes
        return if nodes.rows.any? { |pair| @nodes[pair >> 32] }
        return Native.parent_fields(@bytes, nodes.rows, key, qualified).map! do |pair|
          parent = pair & 0xffff_ffff
          child = pair >> 32
          [parent.zero? ? nil : field(parent), child.zero? ? nil : field(child)]
        end
      end
      nodes.map do |node|
        owner = node.instance_variable_get(:@parent)
        return unless Integer === owner && owner >= 0 && !@nodes[owner] &&
          node.instance_variable_get(:@storage).equal?(self)
        [get(owner + 13, key), get(node.instance_variable_get(:@record), qualified)]
      end
    end

    def field(record)
      @bytes.unpack1("Z*", offset: record).force_encoding(Encoding::UTF_8)
    end

    # Compare one key at a time, without retaining a hash or decoding
    # unrelated values. A zero-length value differs from a missing key.
    def get(record, key, presence = false)
      return unless key.is_a?(String)
      size = key.bytesize
      cursor = @bytes.index("\0", record) + 1
      # XML id is a frequent first key. Check the delimiter as well, so
      # longer names such as ids still use the ordinary field scan.
      if key == "id" && @bytes.getbyte(cursor) == 105 &&
          @bytes.getbyte(cursor + 1) == 100 && @bytes.getbyte(cursor + 2) == 0
        return presence ? true : field(cursor + 3)
      end
      # Only reuse a previously matched long lexical key at this exact
      # position. The terminating NUL excludes longer names.
      lookup = @lookup
      if lookup && lookup[0] == key && @bytes.match?(lookup[1], cursor)
        return presence ? true : field(cursor + size + 1)
      end
      until @bytes.getbyte(cursor) == 0
        mid = @bytes.index("\0", cursor)
        if mid - cursor == size
          i = 0
          i += 1 while i < size && @bytes.getbyte(cursor + i) == key.getbyte(i)
          if i == size
            if @shared_scope && !lookup && size.between?(4, 128)
              literal = key.dup.freeze
              @lookup = [literal, /\G#{Regexp.escape(literal.b)}\x00/n].freeze
            end
            return presence ? true : field(mid + 1)
          end
        end
        cursor = @bytes.index("\0", mid + 1) + 1
      end
      nil
    end

    # Share only lexical parts. The same prefix may point at a different
    # namespace on another element, even within a single document.
    def attribute_parts(key)
      @parts ||= {}
      @parts[key] || begin
        colon = key.byteindex(":")
        parts = if colon
          [key.byteslice(0, colon).freeze, key.byteslice(colon + 1..).freeze].freeze
        else
          [nil, -key].freeze
        end
        @parts[key] = parts if @parts.length < 128
        parts
      end
    end

    def attributes(record, limit = nil)
      attrs = nil
      cursor = @bytes.index("\0", record) + 1
      # Root-only bindings let a single hot key reuse its expanded name.
      # Match at this byte and require both the key and value delimiters.
      if block_given? && @key_pattern && @bytes.match?(@key_pattern, cursor)
        offset = cursor + @hot_key.bytesize + 1
        return yield(@hot_key, offset, @hot_local, @hot_ns) if @bytes.index("\0", offset) == limit - 2
      end
      until @bytes.getbyte(cursor) == 0
        key = field(cursor).freeze
        cursor += key.bytesize + 1
        # A single value ends just before the empty-key sentinel. Defer its
        # decoding until the Attr is read. Declarations use the eager path.
        if limit && !attrs && @bytes.index("\0", cursor) == limit - 2
          return {key => cursor} unless block_given?
          return yield(key, cursor, key, nil) unless @shared_scope
          prefix, local = attribute_parts(key)
          ns = prefix && @shared_scope.fetch(prefix)
          if !@key_pattern && key.bytesize <= 128
            @hot_key, @hot_local, @hot_ns = key, local, ns
            @key_pattern = /\G#{Regexp.escape(key.b)}\x00/n
          end
          return yield(key, cursor, local, ns)
        end
        value = field(cursor)
        (attrs ||= {})[key] = value
        cursor += value.bytesize + 1
      end
      attrs || {}
    end

    private

    def cut_inside?(start, limit)
      @sorted_cuts ||= @cuts.keys.sort
      return false if start > @sorted_cuts.last || limit <= @sorted_cuts.first
      cut = @sorted_cuts.bsearch { |offset| offset >= start }
      cut && cut < limit
    end

    def word(offset)
      @bytes.unpack1("V", offset: offset)
    end

    # Only slice validated character payloads from this view. The record
    # headers are binary and all offset searches must stay on @bytes.
    def utf8
      @utf8 ||= @bytes.dup.force_encoding(Encoding::UTF_8).freeze
    end

    def string(start, limit)
      utf8.byteslice(start, limit - start)
    end

    def node(offset)
      @nodes[offset] ||= begin
        header = @bytes.unpack1("Q<", offset: offset + 1)
        parent = header & 0xffff_ffff
        owner = @nodes[parent] || node(parent)
        limit = header >> 32
        if @bytes.getbyte(offset) == 1
          element(offset, owner, @bytes.unpack1("V", offset: offset + 9), limit)
        else
          character(offset, owner, limit)
        end
      end
    end

    def element(offset, owner, start, limit)
      child = Nokogiri::XML::Element.allocate
      child.send(:setup_record, owner, @document, self, offset + 13, start, limit)
      if @scope
        inherited = owner.equal?(@document) ? @scope : owner.instance_variable_get(:@attribute_scope)
        child.send(:resolve_record, inherited)
        if @root_scope
          # All descendants are unprefixed and have no local declarations.
          # The root itself can be prefixed, so use its default binding.
          @shared_scope = child.instance_variable_get(:@attribute_scope)
          @scope = nil
          default = @shared_scope[nil]
          @shared_namespace = default unless default&.href == ""
        end
      end
      child
    end

    def character(offset, owner, limit)
      kind = @bytes.getbyte(offset)
      klass, name = TYPES.fetch(kind)
      child = klass.allocate
      child.send(:setup_parsed, owner, @document, name, kind, string(offset + 9, limit - 1), nil)
      child
    end
  end
end

module Nokogiri
  module XML
    class Node
      private

      def setup_record(parent, document, arena, record, start, limit)
        @parent = parent
        @document = document
        @node_type = ELEMENT_NODE
        @storage = arena
        @record = record
        @start = start
        @limit = limit
        @document.decorate(self)
      end

      def track_change(arena)
        arena.changed(@record - 13, self) if @storage.equal?(arena)
      end

      def exclude_subtree(arena)
        arena.exclude(@record - 13, @limit) if @storage.equal?(arena)
      end

      def child_list
        return @nodes if @nodes
        # Only materialize siblings where the edit happens. A child list
        # becomes authoritative once built, including after moves.
        # A contiguous element snapshot is already the complete child list.
        # writable_children detaches it before an edit.
        elements = @element_nodes
        @element_nodes = nil
        return @nodes = elements if elements && !@mixed_children
        @nodes = @storage ? @storage.children(@start, @limit, self) : []
      end
    end

    class Document
      private

      attr_reader :arena

      def search_arena
        @arena || @pruned
      end

      def install_arena(bytes)
        @arena = RattleNokogiri::Arena.new(self, bytes)
        @nodes = @arena.children(1, bytes.bytesize, self)
        self
      end
    end
  end
end
