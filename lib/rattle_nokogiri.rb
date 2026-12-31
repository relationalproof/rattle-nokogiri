# Opt in before requiring Nokogiri. Only replace the extension loader.
raise LoadError, "load rattle_nokogiri before nokogiri" if defined?(Nokogiri)
gem "nokogiri", "= 1.19.7"
spec = Gem.loaded_specs.fetch("nokogiri")
extension = File.join(spec.full_gem_path, "lib/nokogiri/extension.rb")
raise LoadError, "unknown Nokogiri layout" unless File.file?(extension)

require "strscan"
require "stringio"
require_relative "rattle_nokogiri/native"
require_relative "rattle_nokogiri/events"
require_relative "nokogiri/encoding"
require_relative "nokogiri/tree"
require_relative "rattle_nokogiri/arena"
require_relative "nokogiri/reader"
require_relative "rattle_nokogiri/namespaces"
require_relative "nokogiri/entities"
require_relative "nokogiri/xpath"
$LOADED_FEATURES << extension
require "nokogiri"
require_relative "rattle_nokogiri/html"

# Preserve the gem's ordering and decorators for mixed or edited sets.
module RattleNokogiri
  module BatchText
    ORIGINAL_TEXT = Nokogiri::XML::Element.instance_method(:text)
    private_constant :ORIGINAL_TEXT

    # Like the gem, capture length once so appended nodes wait until the
    # next pass. The backing array can detach during the block.
    def each
      return enum_for(:each) unless block_given?
      if @document.instance_variable_get(:@decorators)
        # Decorators can override length and indexing. Snapshot the count,
        # then dispatch every access through the decorated receiver.
        count = length
        index = 0
        while index < count
          yield self[index]
          index += 1
        end
        return self
      end
      materialize if @pending
      members = @members
      members&.length&.times { |i| yield(@view ? resolve_member(@members[i]) : members[i]) }
      self
    end

    # A frozen snapshot cannot grow while Array#map is yielding. Push
    # detaches the receiver, preserving the gem's initial iteration length.
    def map(&block)
      if @pending
        reader = if block.equal?(:text.to_proc)
          :text
        elsif block.equal?(:content.to_proc)
          :content
        elsif block.equal?(:inner_text.to_proc)
          :inner_text
        end
        if reader && !@document.instance_variable_get(:@decorators) &&
            Nokogiri::XML::Element.instance_method(reader) == ORIGINAL_TEXT
          values = if Arena::PackedResults === @pending
            arena = @document.send(:arena) || @document.instance_variable_get(:@namespace_arena)
            arena&.projected_texts(@pending)
          elsif @document.send(:arena)
            @pending.send(:original_texts)
          end
          return values if values
        end
        materialize
      end
      return super unless !@view && block && @members&.frozen? && !@document.instance_variable_get(:@decorators)
      @members.map(&block)
    end

    # Frozen membership gives Array#sum the same snapshot as #each.
    # Mutable sets and decorators still control iteration through Enumerable.
    def sum(initial = 0, &)
      materialize if @pending
      return super unless !@view && @members&.frozen? && !@document.instance_variable_get(:@decorators)
      @members.sum(initial, &)
    end

    # Adapter extension equivalent to map { |n| n.element_children.map(&:text) }.
    def element_text_rows
      if @pending
        result = pending_rows(nil)
        return result if result
        materialize
      end
      if @members && (arena = document.send(:arena)) && !document.instance_variable_get(:@decorators)
        result = arena.joined_text(@members, rows: true)
        return result if result
      end
      map { |node| node.element_children.map(&:text) }
    end

    private def pending_rows(key)
      return if document.instance_variable_get(:@decorators)
      document.send(:arena)&.child_rows(@pending, key)
    end

    def attribute_text_rows(key)
      if @pending
        result = pending_rows(key) if key.is_a?(String)
        return result if result
        materialize
      end
      if @members && key.is_a?(String) && (arena = document.send(:search_arena)) &&
          !document.instance_variable_get(:@decorators)
        result = arena.attribute_text(@members, key)
        return result if result
      end
      map { |node| [node[key], node.text] }
    end

    # Pair a lexical parent attribute with a namespaced attribute on
    # each selected child. Preserve order, duplicates and missing values.
    def parent_attribute_rows(key, local, uri)
      if (@members || @pending) && (arena = @document.instance_variable_get(:@namespace_arena)) &&
          !@document.instance_variable_get(:@decorators) && String === key && String === local
        rows = arena.parent_attributes(@members || @pending, key, local, uri)
        return rows if rows
      end
      map do |node|
        owner = node.parent
        [owner&.element? ? owner[key] : nil, node.attribute_with_ns(local, uri)&.value]
      end
    end

    def inner_text
      if @pending
        unless @document.instance_variable_get(:@decorators)
          joined = @document.send(:arena)&.child_rows(@pending, join: true)
          return joined if joined
        end
        materialize
      end
      if @members && @members.length > 1 && (arena = document.send(:arena)) &&
          !document.instance_variable_get(:@decorators)
        joined = arena.joined_text(@members)
        return joined if joined
      end
      super
    end

    alias_method :text, :inner_text
  end
end
Nokogiri::XML::NodeSet.prepend(RattleNokogiri::BatchText)
