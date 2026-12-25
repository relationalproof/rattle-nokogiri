# Compare two built adapters on exactly the same current fixtures and Ruby.
require "json"
require "open3"
require "rbconfig"

module Revisions
  module_function

  def sample(root)
    backend = File.join(root, "bazel-bin/native/backend")
    loader = File.join(root, "lib/rattle_nokogiri.rb")
    raise "missing build in #{root}" unless File.file?(backend) && File.file?(loader)
    out, err, status = Open3.capture3({"RATTLE_NOKOGIRI_LIBRARY" => backend},
      RbConfig.ruby, "-r#{loader}", File.join(__dir__, "workloads.rb"), "worker", "revision")
    raise err unless status.success?
    JSON.parse(out)
  end

  def ratios(pairs, name)
    control = pairs.first.first.fetch(name)
    pairs.map do |before, after|
      times = [before, after].map do |run|
        size, (ms, _objects), result = run.fetch(name)
        raise "result mismatch for #{name}" unless size == control.first && result == control.last
        raise "invalid timing for #{name}" unless ms.positive?
        ms
      end
      times.last.fdiv(times.first)
    end.sort
  end

  def check(pairs)
    names = pairs.first.first.keys
    raise "missing workloads" if names.empty? || pairs.flatten(1).any? { |run| run.keys.sort != names.sort }
    names.filter_map do |name|
      times = ratios(pairs, name)
      mid = times.length / 2
      median = (times[mid - 1] + times[mid]) / 2
      low = times[mid / 2]
      printf "%-20s median %.3fx  Q1 %.3fx\n", name, median, low
      name if median > 1.10 && low > 1.05
    end
  end
end

if $PROGRAM_NAME == __FILE__
  abort "usage: ruby bench/revisions.rb BASE_BUILD" unless ARGV.size == 1
  roots = [File.expand_path(ARGV.first), File.expand_path("..", __dir__)]
  pairs = Array.new(20) do |i|
    order = i.even? ? roots : roots.reverse
    samples = order.map { |root| Revisions.sample(root) }
    i.even? ? samples : samples.reverse
  end
  slow = Revisions.check(pairs)
  abort "time regression in #{slow.join(', ')}" unless slow.empty?
end
