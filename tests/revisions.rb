require_relative "../bench/revisions"

def sample(ms, result = ["茶", ""])
  {"fixture" => [16, [ms, 123], result]}
end

def rejected(message)
  yield
  raise "expected #{message}"
rescue RuntimeError => error
  raise unless error.message.start_with?(message)
end

pairs = Array.new(20) { [sample(10), sample(12)] }
raise unless Revisions.check(pairs) == ["fixture"]
6.times { |i| pairs[i][1] = sample(10) }
raise unless Revisions.check(pairs).empty?
pairs.each { |pair| pair[1] = sample(11) }
raise unless Revisions.check(pairs).empty?
pairs.last[1] = sample(11, ["", "茶"])
rejected("result mismatch") { Revisions.check(pairs) }
pairs.last[1] = sample(0)
rejected("invalid timing") { Revisions.check(pairs) }
pairs.last[1] = {}
rejected("missing workloads") { Revisions.check(pairs) }
puts "PASS paired timing thresholds, noise and result validation"
