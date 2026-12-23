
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
        doc = new
        parents = [doc]
        Reader.from_memory(source, url, encoding, ParseOptions::STRICT).each do |entry|
          parent = parents.last
          case entry.node_type
          when Reader::TYPE_ELEMENT
            node = doc.create_element(entry.name, entry.attribute_hash)
            parent.add_child(node)
            parents << node unless entry.empty_element?
          when Reader::TYPE_END_ELEMENT
            parents.pop
          when Reader::TYPE_TEXT, Reader::TYPE_SIGNIFICANT_WHITESPACE
            parent.add_child(doc.create_text_node(entry.value))
          when Reader::TYPE_COMMENT
            parent.add_child(doc.create_comment(entry.value))
          when Reader::TYPE_CDATA
            parent.add_child(doc.create_cdata(entry.value))
          else
            raise ArgumentError, "unsupported XML event"
          end
        end
        doc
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
