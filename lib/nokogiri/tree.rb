# In-memory primitives for the gem's Ruby node operations. Only nodes
# constructed in one document are supported. No markup is parsed here.
module Nokogiri
  module XML
    class Namespace
      attr_reader :prefix, :href

      def initialize(document, prefix, href)
        @document = document
        @prefix = prefix && prefix.dup
        @href = href.dup
      end
    end

    class Node
      attr_reader :document, :parent, :node_type, :namespace
      attr_accessor :line

      # The gem's Node#initialize intentionally leaves storage to the
      # extension. Prepare it before calling the original initializer.
      def self.new(name, document)
        klass = self == Node ? Element : self
        node = klass.allocate
        node.send(:setup_node, name, document, ELEMENT_NODE)
        node.send(:initialize, name, document)
        yield node if block_given?
        node
      end

      def node_name
        @node_name && @node_name.dup
      end

      def node_name=(name)
        @node_name = name.dup
      end

      def pointer_id
        object_id
      end

      def children
        NodeSet.new(document, @nodes)
      end

      def element_children
        NodeSet.new(document, @nodes.select { |node| node.element? })
      end

      def next_sibling
        sibling(1)
      end

      def previous_sibling
        sibling(-1)
      end

      def unlink
        if @parent
          @parent.send(:detach, self)
          @parent = nil
        end
        self
      end

      def encode_special_chars(text)
        text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;").gsub("\r", "&#13;")
      end

      def content
        return @value.dup if @value
        @nodes.reject { |node| node.node_type == COMMENT_NODE }.map { |node| node.content }.join
      end

      def attribute_nodes
        @attrs.values
      end

      def key?(name)
        @attrs.key?(name)
      end

      def add_namespace_definition(prefix, href)
        ns = @definitions[prefix] ||= Namespace.new(document, prefix, href)
        @namespace = ns if prefix.nil?
        ns
      end

      def namespace_definitions
        @definitions.values
      end

      private

      def setup_node(name, document, type)
        @node_name = name && name.dup
        @document = document
        @node_type = type
        @line = 0
        @nodes = []
        @attrs = {}
        @definitions = {}
        document.decorate(self) unless equal?(document)
      end

      def set_namespace(ns)
        @namespace = ns
      end

      def get(name)
        attr = @attrs[name]
        attr.value if attr
      end

      def set(name, value)
        attr = @attrs[name] ||= Attr.new(document, name)
        attr.send(:attach_to, self)
        attr.value = value
      end

      def native_content=(encoded)
        text = encoded.gsub("&#13;", "\r").gsub("&quot;", '"').gsub("&gt;", ">").gsub("&lt;", "<").gsub("&amp;", "&")
        @nodes.dup.each { |node| node.unlink }
        add_child_node(Text.new(text, document)) unless text.empty?
      end

      def attach_to(parent)
        @parent = parent
      end

      def detach(node)
        if node.node_type == ATTRIBUTE_NODE
          @attrs.delete(node.node_name)
        else
          @nodes.delete(node)
        end
      end

      def sibling(offset)
        return unless @parent
        list = @parent.children.to_a
        index = list.index(self) + offset
        list[index] if index >= 0
      end

      def add_child_node(node)
        insert_relative(node, nil, 0)
      end

      def replace_node(node)
        return self if node.equal?(self)
        add_previous_sibling_node(node)
        unlink
      end

      def add_next_sibling_node(node)
        @parent.send(:insert_relative, node, self, 1)
      end

      def add_previous_sibling_node(node)
        @parent.send(:insert_relative, node, self, 0)
      end

      def insert_relative(node, pivot, offset)
        raise ArgumentError, "cross-document move" unless node.document.equal?(document)
        return node if node.equal?(pivot)
        ancestor = self
        while ancestor
          raise ArgumentError, "cyclic tree" if node.equal?(ancestor)
          break if ancestor.equal?(document)
          ancestor = ancestor.parent
        end
        node.unlink
        index = pivot ? @nodes.index(pivot) + offset : @nodes.length
        @nodes[index, 0] = [node]
        node.send(:attach_to, self)
        node
      end
    end

    class Element < Node
    end

    class Document < Node
      attr_reader :encoding

      def encoding=(encoding)
        raise ArgumentError, "only UTF-8 supported" unless [nil, "UTF-8", "US-ASCII"].include?(encoding)
        @encoding = encoding
      end

      def self.new(*args)
        doc = allocate
        kind = doc.is_a?(Nokogiri::HTML4::Document) ? HTML_DOCUMENT_NODE : DOCUMENT_NODE
        doc.send(:setup_node, nil, doc, kind)
        doc.send(:initialize, *args)
        doc
      end

      def root
        @nodes.find { |node| node.element? }
      end

      def root=(node)
        old = root
        add_child_node(node) if node
        old.unlink if old && !old.equal?(node)
        node
      end
    end

    class CharacterData < Node
      private

      def native_content=(text)
        @value = text.dup
      end
    end

    class Comment < CharacterData
      def self.new(document, value)
        node = allocate
        node.send(:setup_node, "comment", document, COMMENT_NODE)
        node.send(:native_content=, value)
        node
      end
    end

    class Text < CharacterData
      def self.new(value, document)
        node = allocate
        if self == CDATA
          node.send(:setup_node, "#cdata-section", document, CDATA_SECTION_NODE)
        else
          node.send(:setup_node, "text", document, TEXT_NODE)
        end
        node.send(:native_content=, value)
        yield node if block_given?
        node
      end
    end

    class CDATA < Text
      def self.new(document, value)
        super(value, document)
      end
    end

    class Attr < Node
      def self.new(document, name)
        attr = allocate
        attr.send(:setup_node, name, document, ATTRIBUTE_NODE)
        attr
      end

      def value=(value)
        @value = value.to_s.dup
      end
    end

    class NodeSet
      def push(node)
        @members ||= []
        @members << node unless @members.include?(node)
        self
      end

      def length
        (@members || []).length
      end

      def [](index, *length)
        values = (@members || [])[index, *length]
        values.is_a?(Array) ? NodeSet.new(document, values) : values
      end

      def to_a
        (@members || []).dup
      end

      def |(other)
        NodeSet.new(document, to_a + other.to_a)
      end

      def unlink
        each { |node| node.unlink }
        self
      end
    end
  end
end
