# frozen_string_literal: true
module Nokogiri
  module XML
    class Document
      # Document.parse handles empty inputs and option blocks. Keep this
      # path XML-only, including when HTML4::Document inherits from us.
      def self.read_memory(source, url, encoding, options)
        raise ArgumentError, "only XML documents supported" unless self == Document
        strict = ParseOptions::DEFAULT_XML & ~ParseOptions::RECOVER
        unless [ParseOptions::DEFAULT_XML, strict, ParseOptions::STRICT, ParseOptions::NONET].include?(options)
          raise ArgumentError, "unsupported XML options"
        end
        raise ArgumentError, "only UTF-8 supported" if encoding && encoding.upcase != "UTF-8"
        begin
          source = source.b.freeze unless source.frozen?
          tape = RattleNokogiri::Native.tape(source, document: true)
        rescue ArgumentError => e
          raise SyntaxError, e.message
        end
        return new.send(:install_arena, tape) if tape.getbyte(0) == 0
        # A normal lexical tape ends in NUL. A bounded optional namespace
        # index follows it, with the lexical length and a non-UTF-8 marker.
        if tape.getbyte(-1) == 255
          length = tape.unpack1("V", offset: tape.bytesize - 5)
          index = tape.byteslice(length, tape.bytesize - length - 5).b.freeze
          tape = tape.byteslice(0, length)
        end
        new.send(:unpack_tree, tape, html: false, source: source, index: index)
      end
    end

    class Node
      EVENT_PREFIX = {1 => "\1", 3 => "\3", 4 => "\4", 8 => "\10"}.freeze
      private_constant :EVENT_PREFIX

      # Both parsers emit preorder rows. The Reader uses a different path
      # because an event cursor must also retain lexical empty tags.
      private def unpack_tree(tape, html:, source: nil, index: nil)
        parent = self
        namespaces = !html && (tape.include?("xmlns") || tape.include?(":"))
        if namespaces
          @namespace_index = index
          @namespace_source = source unless index
          @namespace_rows = []
          scopes = [{"xml" => Namespace.new(document, "xml", "http://www.w3.org/XML/1998/namespace")}]
        end
        fields = tape.split("\0", -1)
        i = 0
        while i < fields.length - 1
          field = fields[i]
          i += 1
          kind = field.getbyte(0)
          if kind == 15
            scopes.pop if namespaces
            parent = parent.parent
            next
          end
          @namespace_rows << nil if namespaces && kind != 1
          # split owns each field. Strip the event code in place.
          value = field
          value.delete_prefix!(EVENT_PREFIX.fetch(kind))
          case kind
          when 1
            attrs = (namespaces || !fields[i].empty?) ? {} : nil
            until (name = fields[i]).empty?
              attrs[name] ||= html ? RattleNokogiri::HTML.decode(fields[i + 1]) : fields[i + 1]
              i += 2
            end
            i += 1
            parent = parent.send(:append_parsed, Element.allocate, value, 1, nil, attrs)
            if namespaces
              scopes << parent.send(:bind_namespaces, value, scopes.last)
              @namespace_rows << parent
            end
          when 3
            value = RattleNokogiri::HTML.decode(value) if html
            parent.send(:append_parsed, Text.allocate, "text", 3, value, nil)
          when 4
            parent.send(:append_parsed, CDATA.allocate, "#cdata-section", 4, value, nil)
          when 8
            parent.send(:append_parsed, Comment.allocate, "comment", 8, value, nil)
          end
        end
        self
      end
    end

    # The gem provides .new, #initialize, #attributes, #each and the
    # self_closing? alias. Rattle validates a bounded document on first read.
    class Reader
      def self.from_memory(source, url, encoding, options)
        raise ArgumentError, "only UTF-8 supported" if encoding && encoding.upcase != "UTF-8"
        raise ArgumentError, "unsupported XML options" unless options == ParseOptions::STRICT
        reader = allocate
        reader.send(:initialize, source, url, encoding)
        reader
      end

      def read
        unless @events
          @events = RattleNokogiri::Native.events(source)
          @index = 0
        end
        @event = @events[@index]
        @index += 1 if @event
        self if @event
      rescue ArgumentError => failure
        error = SyntaxError.new(failure.message)
        @errors << error
        @events = []
        @index = 0
        raise error
      end

      def node_type
        @event ? @event[0] : 0
      end

      def depth
        @event ? @event[1] : 0
      end

      def name
        @event && @event[2]
      end

      def value
        @event && @event[3]
      end

      def value?
        !value.nil?
      end

      def empty_element?
        @event ? @event[4] : true
      end

      def attribute_hash
        @event ? @event[5].dup : {}
      end

      def namespaces
        # The scanner rejects namespace declarations and qualified names.
        {}
      end

      def attributes?
        @event && !@event[5].empty? ? true : false
      end

      def attribute_count
        node_type == TYPE_ELEMENT ? @event[5].length : 0
      end

      def attribute(key)
        @event && @event[5][key]
      end

      def attribute_at(index)
        @event && @event[5].values[index]
      end
    end
  end
end
