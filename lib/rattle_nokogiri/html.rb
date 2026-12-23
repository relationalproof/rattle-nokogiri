# Fragment construction works in the target document so Loofah's decorators
# apply to each new node. Policy decisions stay in the installed scrubbers.
module RattleNokogiri
  module HTML
    BLOCK = %w[div ul ol li table tbody tr td blockquote dl dt dd form body html].freeze
    VOID = %w[area base br col embed hr img input link meta param source track wbr].freeze
    BOOLEAN = %w[checked compact declare defer disabled ismap multiple nohref noresize noshade nowrap readonly selected].freeze
    REFERENCE = /&(#x[0-9a-fA-F]{1,8}|#\d{1,10}|[A-Za-z][A-Za-z0-9]{1,31});/

    def self.decode(text)
      return text unless text.include?("&")
      text.gsub(REFERENCE) do |ref|
        key = Regexp.last_match(1)
        n = if key.start_with?("#x")
          key[2..].to_i(16)
        elsif key.start_with?("#")
          key[1..].to_i
        else
          Nokogiri::HTML4::NamedCharacters[key]
        end
        next ref unless n
        raise ArgumentError, "invalid character reference" if n.zero? || n > 0x10ffff || n.between?(0xd800, 0xdfff)
        n.chr(Encoding::UTF_8)
      end
    end

    def self.populate(root, source)
      doc = root.document
      parents = [root]
      Native.each_event(source, html: true) do |type, value, attrs|
        case type
        when 1
          node = doc.create_element(value)
          attrs.each { |key, raw| node[key] = decode(raw) }
          parents.last.add_child(node)
          parents << node
        when 3 then parents.last.add_child(doc.create_text_node(decode(value)))
        when 4 then parents.last.add_child(doc.create_cdata(value))
        when 8 then parents.last.add_child(doc.create_comment(value))
        when 15 then parents.pop
        end
      end
      root
    end

    def self.escape(text)
      text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
    end

    def self.write(io, node)
      if node.element?
        name = node.name
        raise ArgumentError, "invalid HTML name" unless name.match?(/\A[a-zA-Z][\w-]*\z/)
        io << "<" << name
        node.attribute_nodes.each do |attr|
          key = attr.name
          raise ArgumentError, "invalid HTML attribute" unless key.match?(/\A[a-zA-Z][\w-]*\z/)
          io << " " << key
          next if BOOLEAN.include?(key)
          value = escape(attr.value)
          quote = value.include?('"') && !value.include?("'") ? "'" : '"'
          io << "=" << quote << (quote == '"' ? value.gsub('"', "&quot;") : value) << quote
        end
        io << ">"
        unless VOID.include?(name)
          children = node.children
          indent = children.length > 1 && BLOCK.include?(name)
          children.each_with_index do |child, i|
            if child.element? && ((i.zero? && indent) || (i > 0 && children[i - 1].element? && (BLOCK.include?(children[i - 1].name) || children[i - 1].name == "p")))
              io << "\n"
            end
            write(io, child)
          end
          io << "\n" if indent && children.last.element?
          io << "</" << name << ">"
        end
      elsif node.text?
        io << escape(node.content)
      elsif node.comment?
        raise ArgumentError, "invalid HTML comment" if node.content.include?("--")
        io << "<!--" << node.content << "-->"
      elsif node.cdata?
        data = node.content
        if !%w[script style].include?(node.parent&.name) && data.match?(/[<>]/)
          raise ArgumentError, "unescaped CDATA outside raw text"
        end
        io << data
      else
        raise NotImplementedError, "unsupported HTML node"
      end
    end
  end
end

module Nokogiri
  module HTML4
    class DocumentFragment
      def self.new(doc, input = nil, encoding_options = nil, options: XML::ParseOptions::DEFAULT_HTML, context: nil)
        raise NotImplementedError, "context parsing" if context || encoding_options
        options = XML::ParseOptions.new(options) if Integer === options
        yield options if block_given?
        raise ArgumentError, "unsupported HTML options" unless options.to_i == XML::ParseOptions::DEFAULT_HTML
        fragment = allocate
        fragment.send(:setup_node, nil, doc, DOCUMENT_FRAG_NODE)
        fragment.instance_variable_set(:@parse_options, options)
        RattleNokogiri::HTML.populate(fragment, input || "")
      end
    end
  end

  module XML
    class Node
      private

      def native_write_to(io, encoding, _indent, _options)
        raise NotImplementedError, "only HTML output" unless document.html?
        raise ArgumentError, "only UTF-8 output" unless [nil, "UTF-8", "US-ASCII"].include?(encoding)
        RattleNokogiri::HTML.write(io, self)
        io
      end
    end
  end
end

module Nokogiri
  module HTML4
    class Document
      # Support explicit html/head/body and implied wrappers for body markup.
      # A declaration is accepted only in the short HTML form.
      def self.read_memory(source, url, encoding, options)
        raise ArgumentError, "unsupported HTML options" unless options == XML::ParseOptions::DEFAULT_HTML
        raise ArgumentError, "input over 1 MiB" if source.bytesize > 1_048_576
        doc = new
        doc.encoding = encoding || "UTF-8"
        source = source.sub(/\A\s*<!doctype\s+html\s*>\s*/i, "")
        return doc if source.strip.empty?
        fragment = DocumentFragment.new(doc, source)
        nodes = fragment.children.to_a
        if nodes.first.name == "html"
          raise ArgumentError, "extra document content" if nodes.drop(1).any? { |n| !n.text? || !n.content.strip.empty? }
          doc.root = nodes.first
          if !doc.at_xpath("/html/body") && !doc.at_xpath("/html/head")
            body = doc.create_element("body")
            doc.root.children.each { |n| body.add_child(n) }
            doc.root.add_child(body)
          end
        else
          doc.root = doc.create_element("html")
          doc.root.add_child(nodes.shift) if nodes.first.name == "head"
          if nodes.first&.name == "body" && nodes.length == 1
            doc.root.add_child(nodes.first)
          elsif !nodes.empty?
            body = doc.create_element("body")
            doc.root.add_child(body)
            if nodes.first.text? && !nodes.first.content.strip.empty?
              body = body.add_child(doc.create_element("p"))
            end
            nodes.each { |n| body.add_child(n) }
          end
        end
        doc
      end
    end
  end
end
