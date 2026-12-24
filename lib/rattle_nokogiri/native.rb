require "fiddle/import"

module RattleNokogiri
  module Native
    extend Fiddle::Importer
    dlload ENV.fetch("RATTLE_NOKOGIRI_LIBRARY") { File.expand_path("../../bazel-bin/native/backend", __dir__) }
    extern "size_t rn_axis(void*, size_t, unsigned char, void*, size_t)"

    def self.axis(parents, sources, tests, deep)
      n = parents.length
      raise ArgumentError unless n.between?(1, 65536) && sources.length == n && tests.length == n
      words = Array.new(n) { |i| (parents[i] << 2) | (sources[i] ? 2 : 0) | (tests[i] ? 1 : 0) }
      input = words.pack("L<*")
      output = "\0".b * n
      raise ArgumentError, "invalid parents" unless rn_axis(input, n, deep ? 1 : 0, output, n) == n
      output.bytes.map! { |b| b == 1 }
    end

    extern "size_t rn_html(void*, size_t, void*, size_t)"

    extern "size_t rn_xml(void*, size_t, void*, size_t)"

    extern "size_t rn_document(void*, size_t, void*, size_t)"

    private_class_method :rn_axis, :rn_html, :rn_xml, :rn_document

    def self.tape(source, html: true, document: false)
      raise ArgumentError, "input over 1 MiB" if source.bytesize > 1_048_576
      input = source.b
      output = "\0".b * (input.bytesize * (document ? 5 : 4) + 32)
      size = if document
        rn_document(input, input.bytesize, output, output.bytesize)
      elsif html
        rn_html(input, input.bytesize, output, output.bytesize)
      else
        rn_xml(input, input.bytesize, output, output.bytesize)
      end
      raise ArgumentError, "invalid or unsupported markup" if size.zero?
      result = output.byteslice(0, size - 1)
      return result.freeze if document && result.getbyte(0) == 0
      result.force_encoding("UTF-8")
    end
  end
end
