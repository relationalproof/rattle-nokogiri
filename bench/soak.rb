# A separate process isolates RSS and live-object counts from the test runner.
require_relative "../lib/rattle_nokogiri"
require "rails-html-sanitizer"

def memory
  GC.start(full_mark: true, immediate_sweep: true)
  status = File.read("/proc/self/status")
  [Integer(status.match(/^VmRSS:\s+(\d+)/)[1]), Integer(status.match(/^VmHWM:\s+(\d+)/)[1]),
   GC.stat(:heap_live_slots)]
end

def batch(xml, sanitizer)
  50.times do |i|
    doc = Nokogiri.XML(xml)
    id = (i * 13 % 200).to_s
    hit = doc.at_xpath("//item[@id='#{id}']")
    raise "wrong selection" unless hit.text == id
    if i % 10 == 0
      hit.unlink
      raise "stale selection" unless doc.css("item").length == 199 && hit.parent.nil?
    end
    expected = "<p>#{id} &amp; x</p>"
    cleaned = sanitizer.sanitize("<p><b>#{id}</b> &amp; x</p>", tags: ["p"])
    raise "wrong sanitizer result" unless cleaned == expected
  end
end

seconds = Integer(ENV.fetch("SOAK_SECONDS", "15"))
abort "SOAK_SECONDS must be positive" unless seconds.positive?
if ARGV == ["large"]
  require_relative "../tests/workloads"
  cases = %i[catalog catalog_batch feed feed_batch drawing article].map do |kind|
    input = Workloads.public_send(kind)
    [kind, input, Workloads.process(kind, input)]
  end
  work = lambda do
    cases.each do |kind, input, expected|
      raise "changed output for #{kind}" unless Workloads.process(kind, input) == expected
    end
  end
  label = "Large soak"
  step = cases.size
  minimum = 10 * step
  3.times { work.call }
else
  abort "usage: ruby bench/soak.rb [large]" unless ARGV.empty?
  xml = "<r>" + 200.times.map { |i| "<item id='#{i}'>#{i}</item>" }.join + "</r>"
  sanitizer = Rails::HTML4::SafeListSanitizer.new
  work = -> { batch(xml, sanitizer) }
  label = "Soak"
  step = 50
  minimum = 1000
  10.times { work.call }
end
rss, _, live = memory
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
count = 0
loop do
  work.call
  count += step
  break if Process.clock_gettime(Process::CLOCK_MONOTONIC) - start >= seconds && count >= minimum
end
after, peak, retained = memory
puts "#{label} #{seconds}s, #{count} iterations, RSS #{rss} -> #{after} KiB, peak #{peak} KiB, live slots #{live} -> #{retained}"
abort "RSS grew by over 32 MiB" if after - rss > 32 * 1024
abort "process peak exceeded 256 MiB" if peak > 256 * 1024
abort "over 5000 live slots retained" if retained - live > 5000
