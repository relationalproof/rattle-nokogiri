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
  end
end
