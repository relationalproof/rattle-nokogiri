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
  file = File.join(tmp, "coverage")
  checks = %w[workloads text_rows lookup dom generated positions namespaces mutation tree encoding html html_text html_document nokogiri_stack rails rails_app nokogiri_reader nokogiri_document nokogiri_queries]
  (checks + %w[nokogiri_query_limits axis tape limits stress records lazy]).each do |name|
    path = File.join(__dir__, "#{name}.rb")
    ref = run(path, "-rnokogiri") if checks.include?(name)
    ref = "rejected\n" * 15 + "unbound prefix\nno variables\n" if name == "nokogiri_query_limits"
    ref = nil if %w[axis tape limits stress records lazy].include?(name)
    out = run(path, "-r#{__dir__}/cover.rb", env: {"COVERAGE_PATH" => file})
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
coverage.each do |kind, hits|
  n = hits.values.count(true)
  ratio = 100.0 * n / hits.size
  printf "Ruby adapter %s %d/%d (%.2f%%)\n", kind, n, hits.size, ratio
  if ENV["SHOW_MISSES"] && kind == :lines
    hits.reject { |_, hit| hit }.keys.group_by(&:first).each { |f, lines| puts "#{File.basename(f)} #{lines.map(&:last).join(',')}" }
  end
  abort "coverage regression for #{kind}" if ratio < {lines: 100, branches: 97}.fetch(kind)
end
