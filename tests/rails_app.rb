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
    def show
      render inline: <<~ERB, locals: {body: params.fetch(:body)}
        <article><%= sanitize(body, tags: %w[p a b], attributes: %w[href]) %></article>
        <aside><%= strip_tags(body) %></aside>
        <footer><%= strip_links(body) %></footer>
        <pre><%= body %></pre>
      ERB
    end
  end

  FixtureApp.routes.draw { get "/page", to: "pages#show" }
  client = Rack::MockRequest.new(FixtureApp)
  ["<p title='x'>茶 &amp; 水 <b>文</b></p>", "<a href='/page'>go</a> <i>now</i>", "", "plain"].each do |body|
    response = client.get("/page", params: {body: body})
    raise "unexpected status #{response.status}" unless response.status == 200
    raise unless response.media_type == "text/html"
    puts response.body
  end
end
