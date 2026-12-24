require "coverage"
Coverage.start(lines: true, branches: true)

at_exit do
  root = File.expand_path("../lib/", __dir__) + "/"
  data = Coverage.result.select { |path, _| path.start_with?(root) }
  File.binwrite(ENV.fetch("COVERAGE_PATH"), Marshal.dump(data))
end
