require_relative "measure"
require_relative "../lib/rattle_nokogiri"
abort "loaded the original extension" if Nokogiri.uses_libxml? || $LOADED_FEATURES.any? { |s| s.end_with?("/nokogiri.so") }
