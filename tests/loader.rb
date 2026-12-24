# Run in a fresh process before the adapter has loaded any Nokogiri classes.
require "tmpdir"
gem "nokogiri", "= 1.19.7"
spec = Gem.loaded_specs.fetch("nokogiri")
installed = spec.full_gem_path
Dir.mktmpdir do |empty|
  begin
    spec.full_gem_path = empty
    require_relative "../lib/rattle_nokogiri"
    raise "accepted missing extension loader"
  rescue LoadError => e
    raise unless e.message == "unknown Nokogiri layout"
    raise if defined?(Nokogiri) || defined?(RattleNokogiri)
  ensure
    spec.full_gem_path = installed
  end
end
puts "missing gem layout rejected before adapter installation"
