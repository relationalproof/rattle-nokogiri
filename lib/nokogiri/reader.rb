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
        return new.send(:install_arena, tape) if tape.getbyte(-1) == 0
        # A qualified tape ends in an ordinal table (FD for root-only scope, FE otherwise), followed by
        # the optional expanded-name index (FF) when it fits.
        if tape.getbyte(-1) == 255
          length = tape.unpack1("V", offset: tape.bytesize - 5)
          index = tape.byteslice(length, tape.bytesize - length - 5).freeze
          tape = tape.byteslice(0, length)
        end
        new.send(:install_qualified, tape, source, index)
      end

      private def install_qualified(tape, source, index)
        base = tape.unpack1("V", offset: tape.bytesize - 5)
        # Keep ordinals packed until a query selects them.
        @namespace_rows = tape.byteslice(base, tape.bytesize - base - 5).freeze
        @namespace_index = index
        @namespace_source = source unless index
        scope = {"xml" => Namespace.new(self, "xml", "http://www.w3.org/XML/1998/namespace")}
        @namespace_arena = RattleNokogiri::Arena.new(self, tape.byteslice(0, base).freeze, scope, tape.getbyte(-1) == 253)
        @nodes = @namespace_arena.children(1, base, self)
        self
      end
    end

    class Node
      # The fragment scanner lowercases ASCII names before emission.
      # Only internal names are shared. Node#name returns a mutable copy.
      SHORT_TAGS = Array.new(26) { |i| (97 + i).chr(Encoding::UTF_8).freeze }.freeze
      private_constant :SHORT_TAGS

      # Skip end events and empty attribute sentinels without allocating
      # a separate Ruby string for each delimiter in a scrubber tree.
      private def unpack_html(tape)
        # Close events follow parsed nesting even if a decorator overrides parent.
        ancestors = []
        parent = self
        i = 0
        while i < tape.bytesize
          kind = tape.getbyte(i)
          if kind == 15
            parent = ancestors.pop
            i += 2
            next
          end
          value = if kind == 1 && tape.getbyte(i + 2) == 0
            SHORT_TAGS.fetch(tape.getbyte(i + 1) - 97)
          # Inline separators share storage. Text#content returns a mutable copy.
          elsif kind == 3 && tape.getbyte(i + 1) == 32 && tape.getbyte(i + 2) == 0
            " "
          else
            tape.unpack1("Z*", offset: i + 1).force_encoding(Encoding::UTF_8)
          end
          i += value.bytesize + 2
          case kind
          when 1
            attrs = nil
            until tape.getbyte(i) == 0
              name = tape.unpack1("Z*", offset: i).force_encoding(Encoding::UTF_8)
              i += name.bytesize + 1
              raw = tape.unpack1("Z*", offset: i).force_encoding(Encoding::UTF_8)
              i += raw.bytesize + 1
              (attrs ||= {})[name.freeze] ||= RattleNokogiri::HTML.decode_owned(raw)
            end
            i += 1
            ancestors << parent
            parent = parent.send(:append_parsed, Element.allocate, value, 1, nil, attrs)
          when 3
            value = RattleNokogiri::HTML.decode_owned(value)
            parent.send(:append_parsed, Text.allocate, "text", 3, value, nil)
          when 4
            parent.send(:append_parsed, CDATA.allocate, "#cdata-section", 4, value, nil)
          when 8
            parent.send(:append_parsed, Comment.allocate, "comment", 8, value, nil)
          else
            raise ArgumentError, "unknown HTML event kind"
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
