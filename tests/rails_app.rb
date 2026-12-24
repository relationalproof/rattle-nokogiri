# Exercise the real routing, controller and ERB stack without a server or DB.
ENV["RAILS_ENV"] = "test"
require "nokogiri"
require "tmpdir"
require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "rails-html-sanitizer"

Dir.mktmpdir do |root|
  class FixtureApp < Rails::Application
    config.eager_load = false
    config.logger = Logger.new(nil)
    config.action_view.sanitizer_vendor = Rails::HTML4::Sanitizer
  end
  FixtureApp.config.root = root
  FixtureApp.initialize!

  class PagesController < ActionController::Base
    def preview
      cleaner = Loofah::Scrubber.new(direction: :bottom_up) do |node|
        if node.element?
          node.attribute_nodes.each { |attr| attr.remove unless attr.name == "title" }
          node.remove if node.name == "aside"
        end
        Loofah::Scrubber::CONTINUE
      end
      render inline: <<~ERB, locals: {body: params.fetch(:body), cleaner: cleaner}
        <% cleaned = sanitize(body, scrubber: cleaner) %>
        <%= content_tag(:section, cleaned, class: "preview") %>
        <%= link_to(strip_tags(body), "/page") %>
        <%= cleaned.html_safe? %>
      ERB
    end

    def show
      render inline: <<~ERB, locals: {body: params.fetch(:body)}
        <article><%= sanitize(body, tags: %w[p a b], attributes: %w[href]) %></article>
        <aside><%= strip_tags(body) %></aside>
        <footer><%= strip_links(body) %></footer>
        <pre><%= body %></pre>
      ERB
    end
  end

  FixtureApp.routes.draw do
    get "/page", to: "pages#show"
    get "/preview", to: "pages#preview"
  end
  client = Rack::MockRequest.new(FixtureApp)
  ["<p title='x'>茶 &amp; 水 <b>文</b></p>", "<a href='/page'>go</a> <i>now</i>", "", "plain"].each do |body|
    response = client.get("/page", params: {body: body})
    raise "unexpected status #{response.status}" unless response.status == 200
    raise unless response.media_type == "text/html"
    puts response.body
  end

  inputs = ["<p class='body' title='茶 &amp; 水'>文<b>字</b></p><aside>note</aside>",
            "<b id='x'>A &amp; B</b>", "plain", ""]
  (inputs + [inputs.first]).each do |body|
    response = client.get("/preview", params: {body: body})
    raise "unexpected preview response" unless response.status == 200 && response.media_type == "text/html"
    puts response.body
  end
end
