# frozen_string_literal: true
# Fragment construction works in the target document so Loofah's decorators
# apply to each new node. Policy decisions stay in the installed scrubbers.
module RattleNokogiri
  module HTML
    BLOCK = %w[div hr ul ol li table tbody tr td blockquote dl dt dd form head body html].to_h { |name| [name, true] }.freeze
    TRANSITIONAL = '<!DOCTYPE html PUBLIC "-//W3C//DTD HTML 4.0 Transitional//EN" "http://www.w3.org/TR/REC-html40/loose.dtd">'.freeze
    CONTENT_TYPE = '<meta http-equiv="Content-Type" content="text/html; charset=UTF-8">'.freeze
    VOID = %w[area base br col embed hr img input link meta param source track wbr].to_h { |name| [name, true] }.freeze
    BOOLEAN = %w[checked compact declare defer disabled ismap multiple nohref noresize noshade nowrap readonly selected].to_h { |name| [name, true] }.freeze
    COMMON = {"&amp;" => "&", "&lt;" => "<", "&gt;" => ">", "&quot;" => '"', "&nbsp;" => "\u00a0"}.freeze
    REFERENCE = /&(#x[0-9a-fA-F]{1,8}|#\d{1,10}|[A-Za-z][A-Za-z0-9]{1,31});/

    # The event reader owns the just-unpacked string. A single literal
    # ampersand reference can be shortened in place without rescanning
    # the decoded bytes (e.g. &amp;lt; must remain &lt;).
    def self.decode_owned(text)
      first = text.byteindex("&")
      return text unless first
      if text.byteindex("&amp;", first) == first && !text.byteindex("&", first + 1)
        return text.bytesplice(first, 5, "&")
      end
      # A literal replacement avoids per-reference MatchData and block
      # dispatch. Mixed references still require the single-pass decoder.
      return text.gsub("&amp;", "&") unless text.match?(/&(?!amp;)/)
      text.gsub(REFERENCE) do |ref|
        next COMMON[ref] if COMMON.key?(ref)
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

    def self.escape(text)
      if (at = text.byteindex("&"))
        text = if text.byteindex("&", at + 1)
          text.gsub("&", "&amp;")
        else
          text.dup.bytesplice(at, 1, "&amp;")
        end
      end
      text = text.gsub("<", "&lt;") if text.include?("<")
      text.include?(">") ? text.gsub(">", "&gt;") : text
    end

    def self.write(io, node, owned = false)
      case node.type
      when Nokogiri::XML::Node::HTML_DOCUMENT_NODE, Nokogiri::XML::Node::DOCUMENT_NODE
        io << (node.short_doctype? ? "<!DOCTYPE html>" : TRANSITIONAL) << "\n"
        write(io, node.root) if node.root
        io << "\n"
      when Nokogiri::XML::Node::ELEMENT_NODE
        name = owned ? node.send(:html_name) : node.name
        raise ArgumentError, "invalid HTML name" unless name.match?(/\A[a-zA-Z][\w-]*\z/)
        io << "<" << name
        node.send(:each_html_attribute, owned) do |key, raw|
          raise ArgumentError, "invalid HTML attribute" unless key.match?(/\A[a-zA-Z][\w-]*\z/)
          io << " " << key
          next if BOOLEAN.include?(key)
          value = escape(raw)
          quote = '"'
          if value.include?('"')
            if value.include?("'")
              value = value.gsub('"', "&quot;")
            else
              quote = "'"
            end
          end
          io << "=" << quote << value << quote
        end
        io << ">"
        unless VOID.include?(name)
          children = node.send(:child_list)
          if name == "head" && node.parent&.name == "html" &&
              children.none? { |n| n.name == "meta" && n["http-equiv"]&.casecmp?("Content-Type") }
            io << "\n" unless children.empty?
            io << CONTENT_TYPE
            io << "\n" unless children.empty?
            children.each { |child| write(io, child, owned) }
            io << "\n" unless children.empty?
            io << "</head>"
            return name
          end
          indent = children.length > 1 && BLOCK.include?(name)
          newline = indent
          children.each do |child|
            io << "\n" if newline && child.element?
            child_name = write(io, child, owned)
            newline = child_name && (BLOCK.include?(child_name) || child_name == "p")
          end
          io << "\n" if indent && children.last.element?
          io << "</" << name << ">"
        end
      when Nokogiri::XML::Node::TEXT_NODE
        io << escape(owned ? node.send(:html_value) : node.content)
      when Nokogiri::XML::Node::COMMENT_NODE
        raise ArgumentError, "invalid HTML comment" if node.content.include?("--")
        io << "<!--" << node.content << "-->"
      when Nokogiri::XML::Node::CDATA_SECTION_NODE
        data = node.content
        if !%w[script style].include?(node.parent&.name) && data.match?(/[<>]/)
          raise ArgumentError, "unescaped CDATA outside raw text"
        end
        io << data
      else
        raise NotImplementedError, "unsupported HTML node"
      end
      # The parent uses the emitted tag for block formatting. Non-elements
      # leave name nil, so no second dispatch to a decorated child is needed.
      name
    end
  end
end

module Nokogiri
  module HTML4
    class DocumentFragment
      # A single buffer also works for multiple top-level nodes. Delegate
      # other options to the gem's normal writer and encoding checks.
      def to_html(*args, &block)
        return super unless !block && (args.empty? || (args.size == 1 && args.first == UTF8_OPTIONS))
        output = String.new(encoding: Encoding::UTF_8)
        child_list.each { |node| RattleNokogiri::HTML.write(output, node, true) }
        output
      end

      UTF8_OPTIONS = {encoding: "UTF-8"}.freeze
      private_constant :UTF8_OPTIONS

      def self.new(doc, input = nil, encoding_options = nil, options: XML::ParseOptions::DEFAULT_HTML, context: nil)
        raise NotImplementedError, "context parsing" if context || encoding_options
        options = XML::ParseOptions.new(options) if Integer === options
        yield options if block_given?
        raise ArgumentError, "unsupported HTML options" unless options.to_i == XML::ParseOptions::DEFAULT_HTML
        fragment = allocate
        fragment.send(:setup_node, nil, doc, DOCUMENT_FRAG_NODE)
        fragment.instance_variable_set(:@parse_options, options)
        fragment.send(:unpack_html, RattleNokogiri::Native.tape(input || ""))
      end
    end
  end

  module XML
    class Node
      private

      # Only the private fragment String may borrow stored values.
      # External writers still receive the public copies.
      def html_name
        @node_name || name
      end

      def html_value
        @value || content
      end

      def each_html_attribute(owned)
        unless owned
          attribute_nodes.each { |attr| yield attr.name, attr.value }
          return
        end
        @attrs&.each do |key, attr|
          if attr.is_a?(String)
            yield key, attr
          else
            yield attr.send(:html_name), attr.send(:html_value)
          end
        end
      end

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
      def short_doctype?
        @short_doctype
      end

      # Support explicit html/head/body and implied wrappers for body markup.
      # A declaration is accepted only in the short HTML form.
      def self.read_memory(source, url, encoding, options)
        raise ArgumentError, "unsupported HTML options" unless options == XML::ParseOptions::DEFAULT_HTML
        raise ArgumentError, "input over 1 MiB" if source.bytesize > 1_048_576
        doc = new
        doc.encoding = encoding || "UTF-8"
        declaration = /\A\s*<!doctype\s+html\s*>\s*/i
        doc.instance_variable_set(:@short_doctype, declaration.match?(source))
        source = source.sub(declaration, "")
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

module RattleNokogiri
  module HTMLAttributes
    # Loofah edits the returned snapshot while walking a fragment. Keep
    # the hash independent and reuse the node's canonical Attr wrappers.
    def attributes
      return super unless @document.is_a?(Nokogiri::HTML4::Document)
      result = {}
      @attrs&.each do |key, value|
        attr = value.is_a?(String) ? attribute(key) : value
        result[attr.send(:html_name)] = attr
      end
      result
    end
  end
end
Nokogiri::XML::Node.prepend(RattleNokogiri::HTMLAttributes)
