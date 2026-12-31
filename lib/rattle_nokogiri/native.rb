# frozen_string_literal: true
require "fiddle/import"

module RattleNokogiri
  module Native
    NUL = "\0".b.freeze
    extend Fiddle::Importer
    dlload ENV.fetch("RATTLE_NOKOGIRI_LIBRARY") { File.expand_path("../../bazel-bin/native/backend", __dir__) }
    AXIS = extern("size_t rn_axis(void*, size_t, unsigned char, void*, size_t)")

    def self.axis(parents, sources, tests, deep)
      n = parents.length
      raise ArgumentError unless n.between?(1, 65536) && sources.length == n && tests.length == n
      words = Array.new(n) { |i| (parents[i] << 2) | (sources[i] ? 2 : 0) | (tests[i] ? 1 : 0) }
      input = words.pack("L<*")
      output = NUL * n
      raise ArgumentError, "invalid parents" unless AXIS.call(input, n, deep ? 1 : 0, output, n) == n
      output.bytes.map! { |b| b == 1 }
    end

    HTML = extern("size_t rn_html(void*, size_t, void*, size_t)")

    XML = extern("size_t rn_xml(void*, size_t, void*, size_t)")

    DOCUMENT = extern("size_t rn_indexed_document(void*, size_t, void*, size_t)")

    FIND = extern("size_t rn_find(void*, size_t, void*, size_t, void*, size_t, void*, size_t, unsigned char, void*, size_t)")
    FIND_EXCEPT = extern("size_t rn_find_except(void*, size_t, void*, size_t, void*, size_t, void*, size_t, unsigned char, size_t, size_t, void*, size_t)")

    # Each returned offset represents at least a thirteen-byte header, a
    # nonempty terminated element name and the empty attribute sentinel.
    def self.find(bytes, name, key, value, mode, removed = nil)
      output = NUL * (4 * [bytes.bytesize / 16, 32_768].min)
      size = if removed
        FIND_EXCEPT.call(bytes, bytes.bytesize, name, name.bytesize, key, key.bytesize,
                         value, value.bytesize, mode, removed.begin, removed.end, output, output.bytesize)
      else
        FIND.call(bytes, bytes.bytesize, name, name.bytesize, key, key.bytesize,
                  value, value.bytesize, mode, output, output.bytesize)
      end
      raise ArgumentError, "invalid XML record" unless size.between?(1, output.bytesize / 4 + 1)
      output.unpack("V#{size - 1}")
    end

    EXCLUDE = extern("size_t rn_exclude(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :EXCLUDE
    private_class_method :rn_exclude

    def self.exclude(hits, cuts)
      input = hits.pack("V*")
      output = NUL * input.bytesize
      size = EXCLUDE.call(input, input.bytesize, cuts, cuts.bytesize, output, output.bytesize)
      raise ArgumentError, "invalid cut list" unless size.between?(1, hits.length + 1)
      output.unpack("V#{size - 1}")
    end

    SIBLINGS = extern("size_t rn_siblings(void*, size_t, size_t, size_t, void*, size_t)")
    private_constant :SIBLINGS
    private_class_method :rn_siblings

    def self.siblings(bytes, start, limit, count_only: false)
      raise ArgumentError, "invalid sibling range" unless start.between?(1, limit) && limit < (1 << 20)
      # Each element occupies at least 16 bytes in a validated record stream.
      output = NUL * ((limit - start) / 16 * 8)
      size = SIBLINGS.call(bytes, bytes.bytesize, start, limit, output, output.bytesize)
      raise ArgumentError, "invalid sibling records" unless size.between?(1, output.bytesize / 8 + 1)
      return size - 1 if count_only
      output.unpack("Q<#{size - 1}")
    end

    TEXTS = extern("size_t rn_texts(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :TEXTS
    private_class_method :rn_texts

    def self.texts(bytes, ranges, capacity)
      output = NUL * capacity
      size = TEXTS.call(bytes, bytes.bytesize, ranges, ranges.bytesize, output, capacity)
      raise ArgumentError, "invalid text ranges" unless size.between?(1, capacity + 1)
      output.byteslice(0, size - 1).force_encoding(Encoding::UTF_8)
    end

    ATTRIBUTE_TEXT = extern("size_t rn_attribute_text(void*, size_t, void*, size_t, void*, size_t, void*, size_t)")
    private_constant :ATTRIBUTE_TEXT
    private_class_method :rn_attribute_text

    def self.attribute_text(bytes, ranges, key, capacity)
      output = NUL * capacity
      size = ATTRIBUTE_TEXT.call(bytes, bytes.bytesize, ranges, ranges.bytesize,
                                 key, key.bytesize, output, capacity)
      raise ArgumentError, "invalid attribute ranges" unless size.between?(1, capacity + 1)
      fields = output.byteslice(0, size - 1).split(NUL, -1)
      fields.pop
      Array.new(fields.length / 2) do |i|
        value = fields[2 * i]
        [value.getbyte(0) == 255 ? nil : value.force_encoding(Encoding::UTF_8),
         fields[2 * i + 1].force_encoding(Encoding::UTF_8)]
      end
    end

    TEXT_ROWS = extern("size_t rn_text_rows(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :TEXT_ROWS
    private_class_method :rn_text_rows

    def self.text_rows(bytes, ranges, capacity)
      output = NUL * capacity
      size = TEXT_ROWS.call(bytes, bytes.bytesize, ranges, ranges.bytesize, output, capacity)
      raise ArgumentError, "invalid field ranges" unless size.between?(1, capacity + 1)
      # Each row ends with FF, outside UTF-8. Read fields directly from
      # the binary buffer so we never allocate an intermediate row string.
      cursor = 0
      rows = []
      while cursor < size - 1
        fields = []
        until output.getbyte(cursor) == 255
          field = output.unpack1("Z*", offset: cursor)
          fields << field.force_encoding(Encoding::UTF_8)
          cursor += field.bytesize + 1
        end
        rows << fields
        cursor += 1
      end
      rows
    end

    PATH_FIND = extern("size_t rn_path(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :PATH_FIND
    private_class_method :rn_path

    def self.path_find(bytes, path)
      output = NUL * (4 * [bytes.bytesize / 16, 32_768].min)
      size = PATH_FIND.call(bytes, bytes.bytesize, path, path.bytesize, output, output.bytesize)
      raise ArgumentError, "invalid child path" unless size.between?(1, output.bytesize / 4 + 1)
      output.unpack("V#{size - 1}")
    end

    PATH_ROWS = extern("size_t rn_path_rows(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :PATH_ROWS
    private_class_method :rn_path_rows

    def self.path_rows(bytes, path)
      output = NUL * (8 * [bytes.bytesize / 16, 32_768].min)
      size = PATH_ROWS.call(bytes, bytes.bytesize, path, path.bytesize, output, output.bytesize)
      raise ArgumentError, "invalid packed path" unless size.between?(1, output.bytesize / 8 + 1)
      output.unpack("Q<#{size - 1}")
    end

    PARENT_FIELDS = extern("size_t rn_parent_fields(void*, size_t, void*, size_t, void*, size_t, void*, size_t, void*, size_t)")
    private_constant :PARENT_FIELDS
    private_class_method :rn_parent_fields

    def self.parent_fields(bytes, rows, key, link)
      hits = rows.pack("Q<*")
      out = NUL * hits.bytesize
      count = PARENT_FIELDS.call(bytes, bytes.bytesize, hits, hits.bytesize, key, key.bytesize,
                                 link, link.bytesize, out, out.bytesize)
      raise ArgumentError, "invalid parent field locations" unless count == rows.length + 1
      out.unpack("Q<*")
    end

    LOCATED_NS = extern("size_t rn_location_spans(void*, size_t, void*, size_t, void*, size_t, void*, size_t, void*, size_t)")
    private_constant :LOCATED_NS
    private_class_method :rn_location_spans

    def self.located_ns(index, query, positions, tape)
      output = NUL * (positions.bytesize * 2)
      size = LOCATED_NS.call(index, index.bytesize, query, query.bytesize, positions, positions.bytesize,
                             tape, tape.bytesize, output, output.bytesize)
      raise ArgumentError, "invalid namespace location" unless size.between?(1, positions.bytesize / 4 + 1)
      output.unpack("Q<#{size - 1}")
    end

    INDEX_FIND = extern("size_t rn_indexed_ns(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :INDEX_FIND
    private_class_method :rn_indexed_ns
    NS_FIND = extern("size_t rn_ns(void*, size_t, void*, size_t, void*, size_t)")
    private_constant :NS_FIND
    private_class_method :rn_ns

    def self.ns_find(source, query, count, indexed)
      output = NUL * (4 * count)
      size = (indexed ? INDEX_FIND : NS_FIND).call(source, source.bytesize, query, query.bytesize, output, output.bytesize)
      raise ArgumentError, "invalid namespace selection" unless size.between?(1, count + 1)
      output.unpack("V#{size - 1}")
    end

    private_constant :FIND_EXCEPT, :NUL, :AXIS, :FIND, :HTML, :XML, :DOCUMENT
    private_class_method :rn_find_except, :rn_find, :rn_axis, :rn_html, :rn_xml, :rn_indexed_document

    def self.tape(source, html: true, document: false)
      raise ArgumentError, "input over 1 MiB" if source.bytesize > 1_048_576
      input = source.frozen? ? source : source.b
      capacity = document ? [input.bytesize * 7, input.bytesize + 16 * 65536].min : input.bytesize * 4
      function = document ? DOCUMENT : (html ? HTML : XML)
      # Do not zero-fill or retain the maximum-sized scratch buffer.
      # The native writer reports one plus the initialized prefix length.
      result = Fiddle::Pointer.malloc(capacity + 32, Fiddle::RUBY_FREE) do |output|
        size = function.call(input, input.bytesize, output, output.size)
        raise ArgumentError, "invalid or unsupported markup" unless size.between?(1, output.size + 1)
        output.to_s(size - 1)
      end
      return result.freeze if document && result.getbyte(0) == 0
      result.force_encoding("UTF-8")
    end
  end
end
