require "open3"
require "tmpdir"
require "rbconfig"

def run(path, *args, env: {})
  out, err, status = Open3.capture3(env, RbConfig.ruby, *args, path)
  abort "#{path} failed (#{status})\n#{out}\n#{err}" unless status.success?
  out
end

coverage = {lines: {}, branches: {}}
Dir.mktmpdir do |tmp|
  checks = %w[workloads text_rows lookup dom generated positions namespaces mutation tree encoding html html_text html_document nokogiri_stack rails rails_app nokogiri_reader nokogiri_document nokogiri_queries]
  (checks + %w[nokogiri_query_limits axis tape limits stress records lazy loader]).each do |name|
    file = File.join(tmp, "#{name}.coverage")
    path = File.join(__dir__, "#{name}.rb")
    ref = run(path, "-rnokogiri") if checks.include?(name)
    ref = "rejected\n" * 15 + "unbound prefix\nno variables\n" if name == "nokogiri_query_limits"
    ref = nil if %w[axis tape limits stress records lazy loader].include?(name)
    preload = name == "loader" ? "measure" : "cover"
    out = run(path, "-r#{__dir__}/#{preload}.rb", env: {"COVERAGE_PATH" => file})
    abort "empty output from #{name}" if out.empty?
    if ref && out != ref
      index = (0...[ref.lines.size, out.lines.size].max).find { |i| ref.lines[i] != out.lines[i] }
      abort "#{name} line #{index + 1}: expected #{ref.lines[index].inspect}, got #{out.lines[index].inspect}"
    end
    puts "PASS #{name} (#{ref ? "#{out.lines.size} lines" : out.strip})"
    Marshal.load(File.binread(file)).each do |source, counts|
      counts[:lines].each_with_index { |n, i| coverage[:lines][[source, i + 1]] ||= n.positive? unless n.nil? }
      counts[:branches].each do |branch, arms|
        arms.each { |arm, n| coverage[:branches][[source, branch, arm]] ||= n.positive? }
      end
    end
  end
end
missing = Dir[File.expand_path("../lib/**/*.rb", __dir__)] - coverage[:lines].keys.map(&:first)
abort "unmeasured adapter files #{missing.inspect}" unless missing.empty?
coverage.each do |kind, hits|
  n = hits.values.count(true)
  ratio = 100.0 * n / hits.size
  printf "Ruby adapter %s %d/%d (%.2f%%)\n", kind, n, hits.size, ratio
  if ENV["SHOW_MISSES"] && kind == :lines
    hits.reject { |_, hit| hit }.keys.group_by(&:first).each { |f, lines| puts "#{File.basename(f)} #{lines.map(&:last).join(',')}" }
  end
  if ENV["SHOW_MISSES"] && kind == :branches
    hits.each do |(file, branch, arm), hit|
      puts "#{File.basename(file)}:#{branch[2]} missing #{arm[0]} at #{arm[2]}" unless hit
    end
  end
  abort "coverage regression for #{kind}" unless n == hits.size && n.positive?
end
