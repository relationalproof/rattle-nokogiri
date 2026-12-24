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

    def initialize(doc, bytes)
      @bytes = bytes
      @nodes = {0 => doc}
    end

    MODES = {nil => 0, present: 1, equal: 2, word: 3}.freeze

    def lookup(name, filters)
      return unless name.is_a?(String) && filters.length <= 1
      op, key, expected = filters.first
      mode = MODES[op]
      return unless mode && !key.is_a?(Array)
      offsets = Native.find(@bytes, name, key.to_s, expected.to_s, mode)
      offsets.map! { |offset| node(offset) }
    end

    def children(start, limit, owner)
      list = []
      while start < limit
        finish = word(start + 5)
        list << (@nodes[start] || node(start, owner, finish))
        start = finish
      end
      list
    end

    # Avoid creating a Text wrapper just to read a single text-only child.
    def text(start, limit)
      return "" if start == limit
      return unless @bytes.getbyte(start) == 3 && word(start + 5) == limit
      string(start + 9, limit - 1)
    end

    private

    def word(offset)
      @bytes.unpack1("V", offset: offset)
    end

    def string(start, limit)
      @bytes.byteslice(start, limit - start).force_encoding("UTF-8")
    end

    def node(offset, owner = nil, limit = nil)
      @nodes[offset] ||= begin
        owner ||= node(word(offset + 1))
        kind = @bytes.getbyte(offset)
        limit ||= word(offset + 5)
        start = offset + 9
        if kind == 1
          stop = @bytes.index("\0", start)
          name = string(start, stop)
          attrs = {}
          cursor = stop + 1
          until @bytes.getbyte(cursor) == 0
            mid = @bytes.index("\0", cursor)
            last = @bytes.index("\0", mid + 1)
            attrs[string(cursor, mid)] = string(mid + 1, last)
            cursor = last + 1
          end
          child = Nokogiri::XML::Element.allocate
          child.send(:setup_record, owner, name, kind, attrs, nil, cursor + 1, limit)
        else
          klass, name = TYPES.fetch(kind)
          child = klass.allocate
          child.send(:setup_record, owner, name, kind, {}, string(start, limit - 1), nil, nil)
        end
        child
      end
    end
  end
end

module Nokogiri
  module XML
    class Node
      private

      def setup_record(parent, name, kind, attrs, value, start, limit)
        @parent = parent
        @document = parent.document
        @node_name = name
        @node_type = kind
        @line = 0
        @attrs = attrs
        @value = value
        @definitions = {}
        @start = start
        @limit = limit
        @document.decorate(self)
      end

      def child_list
        @nodes ||= @start ? document.send(:arena).children(@start, @limit, self) : []
      end
    end

    class Document
      private

      attr_reader :arena

      def install_arena(bytes)
        @arena = RattleNokogiri::Arena.new(self, bytes)
        @nodes = @arena.children(1, bytes.bytesize, self)
        self
      end

      # Finish any outstanding lazy reads before the first edit. Existing
      # NodeSets keep the same objects, and no stale offset can be queried.
      def expand_tree
        pending = @nodes.dup
        until pending.empty?
          current = pending.pop
          pending.concat(current.send(:child_list)) if current.element?
        end
        @arena = nil
      end
    end
  end
end
