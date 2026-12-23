require_relative "../lib/rattle_nokogiri/native"

# This oracle walks backwards per candidate, independently of the forward scan.
backend = RattleNokogiri::Native
count = 0
[[0, 0, 1, 2, 3, 4], [0, 0, 0, 0, 0, 0], [0, 0, 1, 1, 3, 0], [0, 0, 0, 2, 3, 2]].each do |parents|
  64.times do |mask|
    sources = 6.times.map { |i| mask[i] == 1 }
    [Array.new(6, true), [true, false, true, false, true, true]].each do |tests|
      [false, true].each do |deep|
        expected = 6.times.map do |i|
          next false if i.zero? || !tests[i]
          while i > 0
            i = parents[i]
            break if sources[i] || !deep
          end
          sources[i]
        end
        raise "wrong axis" unless backend.axis(parents, sources, tests, deep) == expected
        count += 1
      end
    end
  end
end
puts "#{count} axis cases"
