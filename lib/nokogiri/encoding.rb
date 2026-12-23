# Ruby interfaces for the Rattle XML subset. The gem's own
# encoding_handler.rb installs its aliases. No native library is loaded.
module Nokogiri
  class EncodingHandler
    attr_reader :name

    def initialize(name)
      @name = name
    end

    @aliases = {}

    class << self
      def [](name)
        target = @aliases[name.upcase] || name
        case target.upcase
        when "UTF-8", "UTF8"
          new("UTF-8")
        when "UTF-16", "UTF-16LE", "UTF-16BE", "ISO-8859-1"
          new(target.upcase)
        when "ISO-2022-JP", "WINDOWS-31J", "CP932", "SHIFT_JIS", "ASCII", "US-ASCII"
          new(target.dup)
        end
      end

      def alias(name, alias_name)
        @aliases[alias_name.upcase] = name.dup
        alias_name
      end

      def delete(name)
        # This Nokogiri version deletes by the exact stored (uppercase) key.
        true if @aliases.delete(name)
      end

      def clear_aliases!
        @aliases.clear
        self
      end
    end
  end
end
