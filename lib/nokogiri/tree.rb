# frozen_string_literal: true
# In-memory primitives for the gem's Ruby node operations. Only nodes
# constructed in one document are supported. No markup is parsed here.
module Nokogiri
  module XML
    class Namespace
      attr_reader :prefix, :href

      def initialize(document, prefix, href)
        @document = document
        @prefix = prefix && prefix.dup.freeze
        @href = href.dup.freeze
      end
    end

    class Node
      attr_reader :document, :parent, :node_type

      def namespace
        defined?(@namespace) ? @namespace : @storage&.shared_namespace
      end

      attr_writer :line

      def line
        defined?(@line) ? @line : 0
      end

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
        @node_name ? @node_name.dup : @storage&.field(@record)
      end

      def node_name=(name)
        document.send(:invalidate_queries, nil, self)
        @node_name = name.dup
      end

      def pointer_id
        object_id
      end

      NO_CHILDREN = [].freeze
      private_constant :NO_CHILDREN

      def children
        return NodeSet.from_snapshot(@document, NO_CHILDREN) if @value && !@nodes
        NodeSet.from_snapshot(@document, (@nodes || child_list).freeze, true)
      end

      def element_children
        elements = if @storage && !@nodes
          # A range can supply a text projection without child wrappers.
          # The original range remains a snapshot even after tree edits.
          if !@element_nodes &&
              @document.send(:arena) && !@document.instance_variable_get(:@decorators)
            return NodeSet.from_range(@document, self)
          end
          @element_nodes ||= @storage.children(@start, @limit, self, true).freeze
        else
          child_list.select(&:element?)
        end
        NodeSet.from_snapshot(document, elements)
      end

      private def original_elements
        return @storage.children(@start, @limit, self, true).freeze if @nodes
        @element_nodes ||= @storage.children(@start, @limit, self, true).freeze
      end

      # Only pending snapshots use this count. Edits switch live reads
      # to the child list and leave the original range unchanged.
      private def original_count
        return unless @limit < (1 << 20) && @limit - @start >= 4096
        @original_count ||= @storage.child_count(@start, @limit)
      end

      # Indexing a wide lazy snapshot needs only the selected wrapper.
      # Store the ordered bounds once for subsequent positive or negative
      # indexes. Full iteration consumes the same packed rows.
      private def indexed_child(index)
        return @element_nodes[index] if @element_nodes
        return false unless @limit < (1 << 20) && @limit - @start >= 4096
        @sibling_rows ||= @storage.sibling_rows(@start, @limit)
        @original_count = @sibling_rows.length
        packed = @sibling_rows[index]
        @storage.indexed_element(self, packed) if packed
      end

      private def original_texts
        @storage.child_texts(@start, @limit)
      end

      def next_sibling
        sibling(1)
      end

      def previous_sibling
        sibling(-1)
      end

      def unlink
        if (owner = Integer === @parent ? parent : @parent)
          owner.send(:detach, self)
          @parent = nil
        end
        self
      end

      def encode_special_chars(text)
        text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;").gsub("\r", "&#13;")
      end

      def content
        return @value.dup if @value
        if !@nodes && @storage
          text = @storage.text(@start, @limit)
          return text if text
        end
        buffer = String.new(encoding: Encoding::UTF_8)
        append_content(buffer)
        buffer
      end

      # Only a single namespace hit can be stored directly. Promote it
      # only when adding another key or detaching it.
      private def promote_attribute
        @attrs = {@attrs.instance_variable_get(:@qualified_key) => @attrs}
      end

      def attribute_nodes
        @attrs ||= @storage.attributes(@record, @start) if @storage
        return [] unless @attrs
        return [@attrs] if @attrs.is_a?(Attr)
        @attrs.each_key { |k| attribute(k) }
        @attrs.values
      end

      def attribute(name)
        @attrs ||= @storage.attributes(@record, @start) if @storage
        return @attrs.instance_variable_get(:@qualified_key) == name ? @attrs : nil if @attrs.is_a?(Attr)
        value = @attrs && @attrs[name]
        return value unless value.is_a?(String) || value.is_a?(Integer)
        if name.include?(":") && (scope = attribute_scope)
          prefix, local = @storage.attribute_parts(name)
          return wrap_attribute(-name, value, local, scope.fetch(prefix))
        end
        wrap_attribute(-name, value)
      end

      private def wrap_attribute(key, value, local = nil, namespace = nil)
        attr = Attr.allocate
        attr.send(:setup_attribute, self, @document, key, value, local, namespace, @storage)
        @attrs[key] = attr
      end

      def key?(name)
        return !!@storage.get(@record, name, true) if @storage && !@attrs
        return @attrs.instance_variable_get(:@qualified_key) == name if @attrs.is_a?(Attr)
        !!@attrs && @attrs.key?(name)
      end

      def add_namespace_definition(prefix, href)
        document.send(:invalidate_queries)
        ns = (@definitions ||= {})[prefix] ||= Namespace.new(document, prefix, href)
        @namespace = ns if prefix.nil?
        ns
      end

      def namespace_definitions
        @definitions ? @definitions.values : []
      end

      private

      def append_content(buffer)
        child_list.each do |child|
          next if child.node_type == COMMENT_NODE
          if child.element?
            child.send(:append_content, buffer)
          else
            buffer << child.content
          end
        end
      end

      def setup_node(name, document, type)
        @node_name = name && name.dup
        @document = document
        @node_type = type
        @nodes = []
        @attrs = {}
        document.decorate(self) unless equal?(document)
      end

      def set_namespace(ns)
        document.send(:invalidate_queries)
        @namespace = ns
      end

      def get(name)
        return @storage.get(@record, name) if @storage && !@attrs
        return attribute(name)&.value if @attrs.is_a?(Attr)
        attr = @attrs && @attrs[name]
        return @storage.field(attr) if attr.is_a?(Integer)
        attr.is_a?(String) ? attr.dup : attr&.value
      end

      def set(name, value)
        attr = attribute(name)
        unless attr
          promote_attribute if @attrs.is_a?(Attr)
          (@attrs ||= {})[name] = attr = Attr.new(document, name)
        end
        attr.send(:attach_to, self)
        attr.value = value
      end

      def native_content=(encoded)
        text = encoded.gsub("&#13;", "\r").gsub("&quot;", '"').gsub("&gt;", ">").gsub("&lt;", "<").gsub("&amp;", "&")
        child_list.freeze.each { |node| node.unlink }
        add_child_node(Text.new(text, document)) unless text.empty?
      end

      # Only used while unpacking a fresh, validated preorder tree.
      # No sibling search, detach or reparenting is required.
      def append_parsed(node, name, type, value, attrs)
        node.send(:setup_parsed, self, @document, name, type, value, attrs)
        # The first child replaces the shared empty list. Later appends
        # still detach any snapshot captured by a decorator.
        if @nodes.equal?(NO_CHILDREN)
          @nodes = [node]
        else
          writable_children << node
        end
        node
      end

      def setup_parsed(parent, document, name, type, value, attrs)
        @parent = parent
        @document = document
        @node_name = name
        @node_type = type
        @nodes = NO_CHILDREN if type == ELEMENT_NODE
        @attrs = attrs if attrs
        @value = value if value
        @document.decorate(self)
      end

      # Both sides of a children snapshot copy on the first mutation.
      # Read-only scrubber visits need no duplicate arrays.
      def writable_children
        list = @nodes || child_list
        list.frozen? ? (@nodes = list.dup) : list
      end

      def attach_to(parent)
        @parent = parent
      end

      def detach(node)
        if node.node_type == ATTRIBUTE_NODE
          promote_attribute if @attrs.is_a?(Attr)
          key = node.instance_variable_get(:@qualified_key) || node.node_name
          return unless @attrs && @attrs[key].equal?(node)
          @document.send(:invalidate_queries, nil, self)
          @attrs.delete(key)
        else
          # A missing child must not leave a cut in the immutable query index.
          list = @nodes || child_list
          # A scrubber often moves the only child out of a frozen
          # snapshot. The empty replacement can be shared immediately.
          if list.length == 1 && list.first.equal?(node)
            @document.send(:invalidate_queries, node)
            @nodes = NO_CHILDREN
            return
          end
          index = list.index { |child| child.equal?(node) }
          return unless index
          @document.send(:invalidate_queries, node)
          writable_children.delete_at(index)
        end
      end

      def sibling(offset)
        return unless (owner = parent)
        list = owner.send(:child_list)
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
        parent.send(:insert_relative, node, self, 1)
      end

      def add_previous_sibling_node(node)
        parent.send(:insert_relative, node, self, 0)
      end

      def insert_relative(node, pivot, offset)
        raise ArgumentError, "cross-document move" unless node.document.equal?(@document)
        return node if node.equal?(pivot)
        return node if pivot && (MergedText === pivot || MergedText === node) && node == pivot
        ancestor = self
        while ancestor
          raise ArgumentError, "cyclic tree" if node.equal?(ancestor)
          break if ancestor.equal?(@document)
          ancestor = ancestor.parent
        end
        text = Text === node && node.node_type == TEXT_NODE
        if text
          node.send(:separate_merge) if MergedText === node
          @document.send(:moving_text, node)
        end
        node.unlink
        @document.send(:invalidate_queries)
        if pivot
          list = writable_children
          pivot = pivot.send(:merged_target) if MergedText === pivot
          index = list.index { |child| child.equal?(pivot) }
          list.insert(index + offset, node)
        else
          list = writable_children
          if text && Text === list.last && list.last.node_type == TEXT_NODE
            node.extend(MergedText) unless MergedText === node
            node.send(:merge_into, list.last)
            return node
          end
          list << node
        end
        node.send(:attach_to, self)
        node
      end
    end

    # Appending to a text tail keeps the existing tree wrapper. The
    # caller's moved wrapper refers to that record until either moves
    # again. Sibling insertion and CDATA do not use this rule.
    module MergedText
      private def merge_into(target)
        target.content = target.content + @value
        @merged = target
        @merge_view = @document.send(:capture_text)
      end

      private def merged_target
        @merged ? @merged.send(:at_snapshot, @merge_view) : self
      end

      private def separate_merge
        return unless @merged
        target = merged_target
        @value = target.content
        target.unlink
        @merged = @merge_view = nil
      end

      def parent
        @merged ? merged_target.parent : super
      end

      def pointer_id
        @merged ? merged_target.pointer_id : super
      end

      def content
        @merged ? merged_target.content : super
      end
      alias_method :text, :content
      alias_method :inner_text, :content
      alias_method :to_str, :content

      private def native_content=(value)
        return super unless @merged
        merged_target.content = value
      end

      def unlink
        return super unless @merged
        merged_target.unlink
        self
      end
      alias_method :remove, :unlink
    end

    class Element < Node
      def parent
        Integer === @parent ? @storage.parent_at(@parent) : @parent
      end
    end

    class Document < Node
      attr_reader :encoding

      # NodeSets taken between moves share one timestamp. Identity
      # hashing stays stable when the first subsequent move marks it.
      class TextView
        attr_reader :sequence
        attr_accessor :changed

        def initialize(sequence)
          @sequence = sequence
        end
      end
      private_constant :TextView

      # The common case (one move) needs no per-snapshot copies. Keep
      # weak timestamps to discard older values on repeated moves.
      private def capture_text
        @current_view ||= begin
          view = TextView.new(@sequence ||= 0)
          (@snapshots ||= ObjectSpace::WeakMap.new)[view] = true
          view
        end
      end

      private def moving_text(node)
        return unless @snapshots
        node.send(:record_move, @sequence, @snapshots)
        @sequence += 1
        @current_view.changed = true if @current_view
        @current_view = nil
      end

      # Removal preserves the original order of the remaining records.
      private def invalidate_queries(removed = nil, changed = nil)
        active = @arena || @pruned
        @pruned = if active && removed
          removed.send(:exclude_subtree, active)
        elsif active && changed
          changed.send(:track_change, active)
        end
        @namespace_arena = @namespace_index = @namespace_source = @namespace_rows = nil if @namespace_rows
        @arena = nil
        @query_cache = nil
      end

      private def query_cache
        @query_cache ||= {}
      end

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
        document.send(:invalidate_queries) if @parent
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
      private def record_move(sequence, snapshots)
        if @moved
          @history ||= ObjectSpace::WeakKeyMap.new
          snapshots.each_key do |view|
            next if view.sequence > @moved || @history.key?(view)
            @history[view] = former_node
          end
        end
        @moved = sequence
        @former = @value
      end

      private def former_node
        @former = Text.new(@former, @document) if @former.is_a?(String)
        @former
      end

      private def at_snapshot(view)
        return self unless @moved && view.sequence <= @moved
        @history && @history[view] || former_node
      end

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
      private def setup_attribute(owner, document, key, value, local, namespace, storage)
        @value_source = storage if value.is_a?(Integer)
        # Decorators can read the Attr immediately.
        @qualified_key = key
        @namespace = namespace if namespace
        @parent = owner
        @document = document
        @node_name = local || key
        @node_type = ATTRIBUTE_NODE
        @value = value
        @document.decorate(self)
      end

      def content
        @value_source ? @value_source.field(@value) : super
      end
      alias_method :text, :content
      alias_method :inner_text, :content

      def self.new(document, name)
        attr = allocate
        attr.send(:setup_node, name, document, ATTRIBUTE_NODE)
        attr
      end

      def value=(value)
        document.send(:invalidate_queries, nil, @parent)
        @value = value.to_s.dup
        @value_source = nil if @value_source
      end
    end

    class NodeSet
      EMPTY_MEMBERS = [].freeze
      NO_LENGTH = Object.new.freeze
      private_constant :EMPTY_MEMBERS, :NO_LENGTH

      # Accept either a private result array or a frozen snapshot.
      def self.from_snapshot(document, nodes, mixed = false)
        allocate.send(:setup_snapshot, document, nodes, mixed)
      end

      # Preserve the gem's decoration order without constructing and
      # iterating an empty input list before installing the snapshot.
      private def setup_snapshot(document, nodes, mixed)
        @document = document
        @view = document.send(:capture_text) if mixed
        document.decorate(self)
        @members = nodes unless nodes.empty?
        self
      end

      def self.from_range(document, owner)
        set = from_snapshot(document, EMPTY_MEMBERS)
        set.instance_variable_set(:@pending, owner)
        set
      end

      def freeze
        materialize if @pending
        super
      end

      private def materialize
        @members = @pending.send(:original_elements)
        @pending = nil
      end

      private def resolve_member(member)
        Text === member ? member.send(:at_snapshot, @view) : member
      end

      def push(node)
        materialize if @pending
        if @view&.changed
          @members = to_a
          @seen = nil
          @view = @document.send(:capture_text)
        end
        @view ||= @document.send(:capture_text) if Text === node
        @members = @members.dup if @members && @members.frozen?
        @members ||= []
        if @members.length < 8
          @members << node unless @members.include?(node)
        else
          unless @seen
            @seen = {}
            @members.each { |member| @seen[member.object_id] = true }
          end
          @members << node unless @seen[node.object_id]
          @seen[node.object_id] = true
        end
        self
      end

      def length
        if @pending
          count = @pending.send(:original_count) unless @document.instance_variable_get(:@decorators)
          return count if count
          materialize
        end
        (@members || EMPTY_MEMBERS).length
      end

      def [](index, length = NO_LENGTH)
        if @pending
          if length.equal?(NO_LENGTH) && Integer === index && !@document.instance_variable_get(:@decorators)
            child = @pending.send(:indexed_child, index)
            return child unless child.equal?(false)
          end
          materialize
        end
        list = @members || EMPTY_MEMBERS
        # Decorated traversal calls [] once per member. An integer index
        # can never produce a slice. Keep range and two-argument handling below.
        if length.equal?(NO_LENGTH) && index.is_a?(Integer)
          item = list[index]
          return @view&.changed ? resolve_member(item) : item
        end
        values = length.equal?(NO_LENGTH) ? list[index] : list[index, length]
        # A slice already owns an ordered subset of unique members.
        return values unless values.is_a?(Array)
        values.map! { |v| resolve_member(v) } if @view
        NodeSet.from_snapshot(document, values.freeze, !!@view)
      end

      def to_a
        materialize if @pending
        values = (@members || EMPTY_MEMBERS).dup
        values.map! { |v| resolve_member(v) } if @view
        values
      end

      def |(other)
        materialize if @pending
        # Preserve first occurrence even if decorators customize hash or eql?.
        seen = {}.compare_by_identity
        (@members || EMPTY_MEMBERS).each { |node| seen[@view ? resolve_member(node) : node] = true }
        other.to_a.each { |node| seen[node] = true }
        NodeSet.from_snapshot(document, seen.keys, true)
      end

      def unlink
        each { |node| node.unlink }
        self
      end
    end
  end
end
