require "nokogiri"

ruby = Nokogiri::VERSION_INFO.fetch("ruby")
puts ruby["version"] == RUBY_VERSION
puts ruby["engine"] == RUBY_ENGINE
puts ruby["gem_platform"] == Gem::Platform.local.to_s
puts ruby["platform"] == RUBY_PLATFORM
puts ruby["description"] == RUBY_DESCRIPTION

doc = Nokogiri::XML("<notes><note id='7'>A &amp; B</note></notes>")
puts doc.root.name
puts doc.root.element_children.first["id"]
puts doc.root.element_children.first.content
puts doc.errors.empty?

require "rails-html-sanitizer"
cleaner = Rails::HTML4::SafeListSanitizer.new
puts cleaner.sanitize("<p><b>note</b> <em>A &amp; B</em></p>", tags: ["p", "b"])
