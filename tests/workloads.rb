# Deterministic, synthetic application documents. Compare the full ordered
# values and post-edit behavior across the two backends, including UTF-8.
require "nokogiri"
require "rails-html-sanitizer"

module Workloads
  CASES = %i[catalog catalog_batch feed feed_batch feed_edges headlines joined_headlines headline_count headline_edges item_rows drawing_links drawing_probe drawing drawing_batch drawing_edges drawing_labels article].freeze

  module_function

  def catalog(count = 6_000)
    rows = Array.new(count) do |i|
      "<product sku='P#{i}' class='stock #{i.even? ? 'local' : 'remote'}'><name>茶 &amp; coffee #{i}</name><price>#{i * 3}</price></product>"
    end
    "<catalog>#{rows.join}</catalog>"
  end

  def catalog_batch
    catalog
  end

  def feed
    items = Array.new(500) do |i|
      "<item><title>更新 #{i}</title><guid>urn:news:#{i}</guid>" \
        "<description><![CDATA[<p>News & notes #{i}</p>]]></description></item>"
    end
    "<rss version='2.0'><channel><title>News</title><link>https://example.org/</link>" \
      "<description>Updates</description>#{items.join}</channel></rss>"
  end

  def feed_edges
    feed
  end

  def feed_batch
    feed
  end

  def headlines
    rows = Array.new(300) { |i| "<title>茶<b>#{i}</b></title>skip<!--gap--><title/>" }
    "<headlines>#{rows.join}</headlines>"
  end

  def joined_headlines
    headlines
  end

  def headline_count
    headlines
  end

  def headline_edges
    headlines
  end

  def item_rows
    rows = Array.new(500) { |i| "<item id='#{i}'><a>茶</a>#{i}</item><!--note-->" }
    "<r>#{rows.join}</r>"
  end

  def drawing_labels
    groups = Array.new(128) do |i|
      "<g><text>茶 #{i}</text><text/><text>Label <tspan>#{i}</tspan></text></g>"
    end
    "<svg xmlns='http://www.w3.org/2000/svg'>#{groups.join}</svg>"
  end

  def drawing_links
    drawing
  end

  def drawing_probe
    drawing
  end

  def drawing_edges
    drawing
  end

  def drawing_batch
    drawing
  end

  def drawing
    groups = Array.new(128) do |i|
      "<g id='g#{i}'><path id='p#{i}' d='M0 0 L#{i} 1'/><use xlink:href='#p#{i}'/></g>"
    end
    "<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink'>#{groups.join}</svg>"
  end

  def article
    Array.new(120) do |i|
      "<p class='body'>章節 #{i} <strong>Tea &amp; coffee</strong> " \
        "<span>notes</span> <a href='https://example.org/#{i}' title='Tea &amp; coffee'>more</a></p>"
    end.join
  end

  def process(kind, input)
    case kind
    when :catalog, :catalog_batch
      doc = Nokogiri.XML(input)
      local = doc.css("product.local")
      raise unless local.size == 3000
      local.first.unlink
      raise unless doc.css("product.local").size == 2999
      return local.attribute_text_rows("sku") if kind == :catalog_batch && local.respond_to?(:attribute_text_rows)
      local.map { |node| [node["sku"], node.text] }
    when :feed, :feed_batch, :feed_edges
      items = Nokogiri.XML(input).xpath("/rss/channel/item")
      raise unless items.size == 500
      return [items.first.text, items.last.text] if kind == :feed_edges
      return items.element_text_rows if kind == :feed_batch && items.respond_to?(:element_text_rows)
      items.map { |item| item.element_children.map(&:text) }
    when :headlines
      Nokogiri.XML(input).root.element_children.map(&:text)
    when :joined_headlines
      Nokogiri.XML(input).root.element_children.text
    when :headline_count
      Nokogiri.XML(input).root.element_children.size
    when :headline_edges
      elements = Nokogiri.XML(input).root.element_children
      [elements.first.text, elements[-2].text, elements.last.text]
    when :item_rows
      items = Nokogiri.XML(input).root.element_children
      return items.attribute_text_rows("id") if items.respond_to?(:attribute_text_rows)
      items.map { |n| [n["id"], n.text] }
    when :drawing_labels
      Nokogiri.XML(input).xpath("//s:text", "s" => "http://www.w3.org/2000/svg").map(&:text)
    when :drawing, :drawing_links, :drawing_probe, :drawing_batch, :drawing_edges
      ns = {"s" => "http://www.w3.org/2000/svg", "x" => "http://www.w3.org/1999/xlink"}
      uses = Nokogiri.XML(input).xpath("//s:use[@x:href]", ns)
      raise unless uses.size == 128
      if kind == :drawing_edges
        return [uses.first, uses.last].map { |n| [n.parent["id"], n.attribute_with_ns("href", ns["x"]).value] }
      end
      return uses.parent_attribute_rows("id", "href", ns["x"]) if kind == :drawing_batch && uses.respond_to?(:parent_attribute_rows)
      if kind == :drawing_probe
        return uses.map do |node|
          raise if node.attribute_with_ns("href", "urn:other")
          node.attribute_with_ns("href", ns["x"]).value
        end
      end
      if kind == :drawing_links
        key = "xlink:href"
        return uses.map { |n| n[key] }
      end
      uses.map { |n| [n.parent["id"], n.attribute_with_ns("href", ns["x"]).value] }
    when :article
      sanitizer = Rails::HTML4::SafeListSanitizer.new
      sanitizer.sanitize(input, tags: %w[p strong a], attributes: %w[href])
    end
  end
end

if $PROGRAM_NAME == __FILE__
  Workloads::CASES.each do |kind|
    result = Workloads.process(kind, Workloads.public_send(kind))
    puts kind
    puts result
  end
end
