# The installed gem handles Searchable, the CSS parser and the XPath visitor.
# This file supplies only the missing native context for an XML element subset.
require "strscan"

module Nokogiri
  module XML
    class Node
      def namespace_scopes
        scopes = {}
        current = self
        while current && !current.document?
          current.namespace_definitions.each do |ns|
            scopes[ns.prefix] ||= ns
          end
          current = current.parent
        end
        scopes.values
      end

      private

      # Avoid constructing a NodeSet and checking for duplicates for each
      # sibling while taking a snapshot. The tree already owns unique nodes.
      def xpath_children
        return @element_nodes ||= @storage.children(@start, @limit, self, true).freeze if @storage && !@nodes
        child_list.select(&:element?)
      end
    end

    class Document
      private def namespace_lookup(name, filters)
        return unless @namespace_rows && filters.size <= 1 && !name.first.empty?
        op, key, value = filters.first
        return if op && op != :equal && op != :present
        uri, local = key.is_a?(Array) ? key : ["", key]
        fields = [*name, uri, local.to_s, value.to_s, op.to_s]
        return if fields.any? { |s| s.include?("\0") }
        query = fields.join("\0")
        return @namespace_arena.located(@namespace_index, query, @namespace_rows) if @namespace_index
        indices = RattleNokogiri::Native.ns_find(@namespace_source, query, @namespace_rows.bytesize / 4, false)
        @namespace_arena.resolve_rows(indices, @namespace_rows)
      end
    end

    class XPathContext
      def initialize(node)
        @node = node
      end

      def register_ns(prefix, href)
        (@bindings ||= {})[prefix.to_s] = href.to_s.dup.freeze
      end

      def register_variable(name, value)
        raise NotImplementedError, "XPath variables are not supported"
      end

      def evaluate(path, handler = nil)
        raise NotImplementedError, "XPath handlers are not supported" if handler
        doc = @node.document
        cache = doc.send(:query_cache)
        key = [@node, path, @bindings]
        unless (result = cache[key])
          result = select_path(path, cache)
          if path.bytesize <= 4096
            cache.shift while cache.length >= 8
            key[1] = path.dup.freeze
            key[2] = @bindings.dup.freeze if @bindings
            cache[key] = result
          end
        end
        return NodeSet.from_range(doc, result) if RattleNokogiri::Arena::PackedResults === result
        NodeSet.from_snapshot(doc, result.freeze)
      end

      private

      def select_path(path, cache)
        # Compile the entire expression before inspecting the tree. A union
        # uses a single snapshot and combines flags in document order.
        paths = compile_path(path)
        root = paths[0][0] ? @node.document : @node
        # Build an index lazily for a single descendant equality. Query
        # different values without rescanning every element of a stable tree.
        deep, name, filters = paths.first.last.first
        simple = paths.length == 1 && paths.first.last.length == 1 && deep == true
        # Each child has exactly one parent. Walking a single child-only
        # path in parent order needs neither deduplication nor a DOM snapshot.
        if paths.length == 1 && root.document.send(:arena) &&
            paths.first.last.all? { |axis, _, predicates| axis == false && predicates.empty? }
          return root.send(:arena).path(paths.first.last) if root.document?
          parents = [root]
          paths.first.last.each do |_, test, _|
            children = []
            parents.each do |parent|
              parent.send(:xpath_children).each do |child|
                children << child if matches_name(child, test)
              end
            end
            parents = children
            break if parents.empty?
          end
          return parents
        end
        if simple && root.document? && name.is_a?(Array)
          hits = root.send(:namespace_lookup, name, filters)
          return hits if hits
        end
        if simple && root.document? && (arena = root.send(:search_arena))
          hits = arena.lookup(name, filters) do |node|
            matches_name(node, name) && filters.all? { |filter| matches_field(node, *filter) }
          end
          return hits if hits
        end
        if simple && filters.length == 1 && filters.first[0] == :equal && path.bytesize <= 4096
          _, attr, value = filters.first
          key = [:index, root, name, attr]
          index = cache[key]
          unless index
            candidates = walk(root, [[false, [[true, name, []]]]])
            index = {}
            candidates.each do |node|
              field = field_value(node, attr)
              (index[field] ||= []) << node if field
            end
            cache.shift while cache.length >= 8
            cache[key] = index
          end
          return index.fetch(value, [])
        end
        walk(root, paths)
      end

      def walk(root, paths)
        nodes, parents = snapshot(root)
        selected = Array.new(nodes.length, false)
        paths.each do |_absolute, steps|
          sources = Array.new(nodes.length, false)
          sources[0] = true
          steps.each do |deep, name, filters|
            tests = nodes.map do |node|
              node.element? && matches_name(node, name)
            end
            filters.each do |op, key, expected|
              case op
              when :position, :last, :before, :after
                select_position!(tests, parents, op, expected, deep == :self)
              else
                tests.each_index do |i|
                  tests[i] &&= matches_field(nodes[i], op, key, expected)
                end
              end
            end
            if deep == :self
              sources[0] = tests[0]
            else
              sources = RattleNokogiri::Native.axis(parents, sources, tests, deep)
            end
          end
          sources.each_with_index { |hit, i| selected[i] = true if hit }
        end
        result = []
        nodes.each_with_index { |node, i| result << node if selected[i] }
        result
      end

      def snapshot(root)
        nodes = []
        parents = []
        pending = [[root, 0]]
        until pending.empty?
          node, parent = pending.pop
          raise ArgumentError, "XPath tree too large" if nodes.length >= 65536
          index = nodes.length
          nodes << node
          parents << parent
          node.send(:xpath_children).reverse_each { |child| pending << [child, index] }
        end
        [nodes, parents]
      end

      def matches_name(node, name)
        return true if name == "*"
        return !node.namespace && node.name == name unless name.is_a?(Array)
        node.namespace&.href == name[0] && (name[1] == "*" || node.name == name[1])
      end

      def field_value(node, key)
        key.is_a?(Array) ? node.attribute_with_ns(key[1], key[0])&.value : node[key]
      end

      def matches_field(node, op, key, expected)
        value = field_value(node, key)
        return false if value.nil?
        case op
        when :equal then value == expected
        when :word then value.split(/[ \t\r\n]+/).include?(expected)
        when :contains then value.include?(expected)
        when :prefix then value.start_with?(expected)
        when :present then true
        else invalid_path
        end
      end

      # XPath positions count the result of earlier predicates per parent.
      # CSS child selectors count all element siblings, even of other types.
      def select_position!(tests, parents, op, expected, self_axis)
        siblings = op == :before || op == :after
        counts = Hash.new(0)
        indexes = (1...tests.length)
        indexes = indexes.reverse_each if op == :after || op == :last
        indexes.each do |i|
          next unless siblings || tests[i]
          p = parents[i]
          counts[p] += 1
          tests[i] &&= counts[p] == expected
        end
        return unless self_axis && tests[0]
        if siblings && @node.parent
          list = @node.parent.element_children.to_a
          at = list.index(@node)
          tests[0] = (op == :after ? list.length - at : at + 1) == expected
        else
          tests[0] = expected == 1
        end
      end

      def invalid_path
        raise Nokogiri::XML::XPath::SyntaxError, "invalid or unsupported XPath"
      end

      def qualified_name(input, element)
        # Searchable rewrites the default "xmlns:" prefix to a bare colon
        # when the native extension does not advertise libxml.
        head = input.scan(/[A-Za-z_][A-Za-z0-9_.-]*/)
        return head unless input.scan(":")
        prefix = head || "xmlns"
        uri = prefix == "xml" ? "http://www.w3.org/XML/1998/namespace" : @bindings&.[](prefix)
        local = (element && input.scan("*")) || input.scan(/[A-Za-z_][A-Za-z0-9_.-]*/)
        invalid_path unless uri && local
        [uri, local]
      end

      def compile_path(path)
        input = StringScanner.new(path)
        branches = []
        loop do
          input.scan(/[ \t\r\n]+/)
          relative = input.scan(".")
          slash = input.scan(/\/\/?/)
          invalid_path if relative && !slash
          absolute = !relative && !slash.nil?
          self_axis = !relative && !slash && input.scan("self::")
          steps = []
          loop do
            input.scan(/[ \t\r\n]+/)
            name = input.scan("*") || qualified_name(input, true)
            invalid_path unless name
            filters = []
            while input.scan(/[ \t\r\n]*\[/)
              input.scan(/[ \t\r\n]+/)
              if input.scan(/(?:position\(\)\s*=\s*)?(\d{1,8})\s*\]/)
                filters << [:position, nil, input[1].to_i]
                next
              elsif input.scan(/last\(\)\s*\]/)
                filters << [:last, nil, 1]
                next
              end
              filters << predicate(input)
              while input.scan(/[ \t\r\n]+and[ \t\r\n]+/)
                filters << predicate(input)
              end
              invalid_path unless input.scan(/[ \t\r\n]*\]/)
            end
            steps << [self_axis ? :self : slash == "//", name, filters]
            self_axis = false
            input.scan(/[ \t\r\n]+/)
            slash = input.scan(/\/\/?/)
            break unless slash
          end
          invalid_path if !branches.empty? && absolute != branches[0][0]
          branches << [absolute, steps]
          break unless input.scan("|")
        end
        invalid_path unless input.eos?
        branches
      end

      def predicate(input)
        input.scan(/[ \t\r\n]+/)
        # The gem emits this exact XPath 1.0 idiom for a CSS class when
        # uses_libxml? is false. No general function evaluation is exposed.
        if input.scan("contains(concat(' ',normalize-space(@class),' '),' ")
          word = input.scan(/[A-Za-z0-9_-]+/)
          invalid_path unless word && input.scan(" ')")
          return [:word, "class", word]
        end
        if input.scan(/count\((preceding|following)-sibling::\*\)=(\d{1,8})/)
          return [input[1] == "preceding" ? :before : :after, nil, input[2].to_i + 1]
        end
        if input.scan(/(starts-with|contains)\(@/)
          op = input[1] == "contains" ? :contains : :prefix
          key = qualified_name(input, false)
          invalid_path unless key && input.scan(/,\s*('[^']+'|"[^"]+")\)/)
          return [op, key, input[1][1...-1]]
        end
        invalid_path unless input.scan("@")
        key = qualified_name(input, false)
        invalid_path unless key
        return [:present, key, nil] unless input.scan(/[ \t\r\n]*=[ \t\r\n]*/)
        literal = input.scan(/'[^']*'/) || input.scan(/"[^"]*"/)
        invalid_path unless literal
        [:equal, key, literal[1...-1]]
      end
    end
  end
end
