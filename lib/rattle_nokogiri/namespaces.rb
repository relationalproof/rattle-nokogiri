# frozen_string_literal: true
module Nokogiri
  module XML
    class Node
      def attribute_with_ns(local, uri)
        if @storage && !@attrs
          @attrs = @storage.attributes(@record, @start) do |key, offset|
            scope = attribute_scope
            prefix, name = scope ? @storage.attribute_parts(key) : [nil, key]
            ns = prefix && scope.fetch(prefix)
            next({key => offset}) unless name == local && ns&.href == uri
            attr = Attr.allocate
            attr.send(:setup_attribute, self, key, offset, name, ns)
            attr
          end
          return @attrs if @attrs.is_a?(Attr)
        elsif @attrs.is_a?(Attr)
          return @attrs if @attrs.name == local && @attrs.namespace&.href == uri
          return nil
        end
        @attrs&.each do |key, value|
          if value.is_a?(String) || value.is_a?(Integer)
            if (scope = attribute_scope)
              prefix, name = @storage.attribute_parts(key)
              next unless name == local
              ns = prefix && scope.fetch(prefix)
              return wrap_attribute(key, value, name, ns) if ns&.href == uri
            else
              return wrap_attribute(key, value) if key == local && uri.nil?
            end
            next
          end
          return value if value.name == local && value.namespace&.href == uri
        end
        nil
      end

      private

      def attribute_scope
        @attribute_scope || @storage&.shared_scope
      end

      # RattleXML validates the complete scope stack before we see this
      # element. Retain declaration identity, including prefix shadowing.
      def resolve_record(inherited)
        qualified = @node_name = @storage.field(@record)
        @attrs = @storage.attributes(@record)
        @attrs.delete_if do |key, value|
          next false unless key == "xmlns" || key.start_with?("xmlns:")
          prefix = key == "xmlns" ? nil : key.delete_prefix("xmlns:")
          (@definitions ||= {})[prefix] = Namespace.new(document, prefix, value)
          true
        end
        scope = @definitions ? inherited.merge(@definitions) : inherited
        if qualified.include?(":")
          prefix, _, @node_name = qualified.partition(":")
          ns = scope[prefix]
        else
          ns = scope[nil]
        end
        @namespace = ns unless ns&.href == ""
        # Retain the original scope even if the element is moved before
        # the first attribute read. Declarations are already validated.
        @attribute_scope = scope
      end
    end
  end
end
