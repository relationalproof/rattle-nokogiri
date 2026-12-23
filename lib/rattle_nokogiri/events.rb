module RattleNokogiri
  module Native
    def self.each_event(input, html:)
      stream = StringScanner.new(tape(input, html: html))
      until stream.eos?
        type = stream.get_byte.ord
        value = stream.scan_until(/\x00/).chop!
        attrs = {}
        if type == 1 || type == 16
          loop do
            key = stream.scan_until(/\x00/).chop!
            break if key.empty?
            field = stream.scan_until(/\x00/).chop!
            attrs[key] ||= field
          end
        end
        yield type, value, attrs
      end
    end

    def self.events(source)
      stack = []
      events = []
      each_event(source, html: false) do |type, value, attrs|
        case type
        when 1, 16
          raise ArgumentError, "namespace in XML Reader" if value.include?(":") || attrs.keys.any? { |k| k.include?(":") || k == "xmlns" }
          events << [1, stack.length, value, nil, type == 16, attrs]
          stack << [value, attrs] if type == 1
        when 15
          name, fields = stack.pop
          events << [15, stack.length, name, nil, false, fields]
        else
          name = {3 => "#text", 4 => "#cdata-section", 8 => "#comment"}.fetch(type)
          type = 14 if type == 3 && value.match?(/\A[ \t\n\r]+\z/)
          events << [type, stack.length, name, value, false, attrs]
        end
      end
      events
    end
  end
end
