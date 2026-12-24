module Nokogiri
  module XML
    class Node
      def attribute_with_ns(local, uri)
        attribute_nodes.find { |attr| attr.name == local && attr.namespace&.href == uri }
      end

      private

      # RattleXML validates the complete scope stack before we see this
      # element. Retain declaration identity, including prefix shadowing.
      def bind_namespaces(qualified)
        @attrs.delete_if do |key, value|
          next false unless key == "xmlns" || key.start_with?("xmlns:")
          prefix = key == "xmlns" ? nil : key.delete_prefix("xmlns:")
          (@definitions ||= {})[prefix] = Namespace.new(document, prefix, value)
          true
        end
        scope = namespace_scopes.to_h { |ns| [ns.prefix, ns] }
        scope["xml"] ||= Namespace.new(document, "xml", "http://www.w3.org/XML/1998/namespace")
        prefix, _, @node_name = qualified.rpartition(":")
        ns = scope[prefix.empty? ? nil : prefix]
        @namespace = ns unless ns&.href == ""
        @attrs.each_key do |key|
          next unless key.include?(":")
          pfx, _, local = key.partition(":")
          attr = attribute(key)
          attr.instance_variable_set(:@node_name, local)
          attr.instance_variable_set(:@qualified_key, key)
          attr.send(:set_namespace, scope.fetch(pfx))
        end
      end
    end
  end
end
