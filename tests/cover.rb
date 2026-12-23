require "coverage"
Coverage.start(lines: true, branches: true)
require_relative "../lib/rattle_nokogiri"
abort "loaded the original extension" if Nokogiri.uses_libxml? || $LOADED_FEATURES.any? { |s| s.end_with?("/nokogiri.so") }

at_exit do
  root = File.expand_path("../lib/", __dir__) + "/"
  data = Coverage.result.select { |path, _| path.start_with?(root) }
  File.binwrite(ENV.fetch("COVERAGE_PATH"), Marshal.dump(data))
end
