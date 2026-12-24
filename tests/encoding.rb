require "nokogiri"
require "nokogiri/version"
require "nokogiri/encoding_handler"

info = Nokogiri::VERSION_INFO
puts info["nokogiri"]["version"]
ruby = info["ruby"]
puts ruby["version"] == RUBY_VERSION
puts ruby["engine"] == RUBY_ENGINE
puts ruby["platform"] == RUBY_PLATFORM
puts ruby["gem_platform"] == Gem::Platform.local.to_s
puts ruby["description"] == RUBY_DESCRIPTION
handler = Nokogiri::EncodingHandler
puts handler["UTF8"].name
puts handler["nokogiri-sentinel"].name
puts handler["Windows-31J"].name
puts handler["unknown-encoding"].nil?
label = "Mode-A"
puts handler.alias("UTF-8", label).equal?(label)
puts handler["mode-a"].name
handler.alias("ISO-2022-JP", label)
puts handler["MODE-A"].name
puts handler.delete(label).nil?
puts handler.delete("MODE-A")
puts handler["Mode-A"].nil?
puts handler.clear_aliases!.equal?(handler)
puts handler["NOKOGIRI-SENTINEL"].nil?
handler.install_default_aliases
puts handler["NOKOGIRI-SENTINEL"].name

require "nokogiri/class_resolver"
require "nokogiri/xml/sax"
encodings = Nokogiri::XML::SAX::Parser::REVERSE_ENCODINGS
puts encodings.size
puts encodings[1]
puts encodings[19]
puts encodings[22]
puts encodings[23].nil?
puts handler["UTF-16LE"].name
