# A small web application in the shape Rack gives one: routing, parameters, a session, ERB pages in a layout, JSON by hand.
# It needs nothing but the standard library, so a package can be trained on it where no gem is installed.
require "erb"
require "time"

module TinyApp
  Post = Struct.new(:id, :title, :body, :author, :created_at, :tags)
  POSTS = (1..40).map do |i|
    Post.new(i, "Post number #{i} <on> \"things\"", "Body of post #{i}. " * 6, i.odd? ? "ada" : "grace & co", Time.utc(2026, 1, 1 + i % 28, 9, i), %w[ruby blood rails].rotate(i))
  end

  module Helpers
    def h(text) = ERB::Util.html_escape(text.to_s)
    def link_to(text, path, **opts) = %(<a href="#{h(path)}"#{opts.map { |k, v| %( #{k}="#{h(v)}") }.join}>#{h(text)}</a>)
    def truncate(text, length: 60) = text.size > length ? "#{text[0, length - 3]}..." : text
    def time_tag(time) = %(<time datetime="#{time.iso8601}">#{time.strftime("%-d %B %Y")}</time>)
    def pluralize(n, word) = "#{n} #{n == 1 ? word : word + "s"}"
  end

  class View
    include Helpers
    LAYOUT = ERB.new(<<~'HTML', trim_mode: "-")
      <!DOCTYPE html>
      <html><head><title><%= h(@title) %></title></head>
      <body class="<%= @session[:theme] || "light" %>">
      <nav><%= link_to "Posts", "/posts", class: "nav" %> <%= link_to "New", "/posts/new" %></nav>
      <% if @flash -%><p class="flash"><%= h(@flash) %></p><% end -%>
      <%= @content %>
      <footer><%= pluralize(@session[:visits].to_i, "visit") %></footer>
      </body></html>
    HTML
    INDEX = ERB.new(<<~'HTML', trim_mode: "-")
      <h1><%= h(@title) %></h1>
      <ul>
      <% @posts.each do |post| -%>
        <li id="post_<%= post.id %>"><%= link_to truncate(post.title), "/posts/#{post.id}" %> by <%= h(post.author) %>,
          <%= time_tag(post.created_at) %> <% post.tags.each do |tag| %><span class="tag"><%= h(tag) %></span><% end %></li>
      <% end -%>
      </ul>
      <p><%= pluralize(@posts.size, "post") %></p>
    HTML
    SHOW = ERB.new(<<~'HTML', trim_mode: "-")
      <article><h1><%= h(@post.title) %></h1><p><%= h(@post.body) %></p><p><%= h(@post.author) %>, <%= time_tag(@post.created_at) %></p></article>
    HTML
    FORM = ERB.new(<<~'HTML', trim_mode: "-")
      <form action="/posts" method="post"><% %w[title body author].each do |f| %><label><%= f.capitalize %> <input name="post[<%= f %>]" value="<%= h(@params.dig("post", f)) %>"></label><% end %></form>
    HTML

    def initialize(session, params) = (@session = session; @params = params)

    def render(page, title, **locals)
      locals.each { |k, v| instance_variable_set("@#{k}", v) }
      @title = title
      @content = page.result(binding)
      LAYOUT.result(binding)
    end
  end

  class App
    def call(env)
      session = (env["rack.session"] ||= {})
      session[:visits] = session[:visits].to_i + 1
      params = parse(env["QUERY_STRING"].to_s)
      path = env["PATH_INFO"]
      view = View.new(session, params)
      case [env["REQUEST_METHOD"], path]
      in ["GET", "/up"] then respond(200, "text/plain", "ok")
      in ["GET", "/posts"]
        posts = POSTS
        posts = posts.select { |p| p.tags.first == params["tag"] } if params["tag"]
        posts = posts.sort_by { |p| params["sort"] == "title" ? p.title : -p.id }.first((params["per"] || 20).to_i)
        respond(200, "text/html", view.render(View::INDEX, "All posts", posts: posts))
      in ["GET", "/posts.json"]
        respond(200, "application/json", "[" + POSTS.map { |p| json(p.to_h) }.join(",") + "]")
      in ["GET", "/posts/new"] then respond(200, "text/html", view.render(View::FORM, "New post"))
      in ["GET", %r{\A/posts/(\d+)\z}]
        post = POSTS.find { |p| p.id == $1.to_i }
        post ? respond(200, "text/html", view.render(View::SHOW, post.title, post: post)) : not_found
      else not_found
      end
    rescue ArgumentError => e
      respond(400, "text/plain", e.message)
    end

    private

    def parse(query)
      query.split("&").each_with_object({}) do |pair, out|
        key, value = pair.split("=", 2).map { |s| s.to_s.tr("+", " ").gsub(/%(\h\h)/) { $1.hex.chr } }
        if key =~ /\A(\w+)\[(\w+)\]\z/ then (out[$1] ||= {})[$2] = value else out[key] = value end
      end
    end

    def json(value)
      case value
      when Hash then "{" + value.map { |k, v| "#{json(k.to_s)}:#{json(v)}" }.join(",") + "}"
      when Array then "[" + value.map { |v| json(v) }.join(",") + "]"
      when String then value.dump
      when Time then json(value.iso8601)
      when nil then "null"
      else value.to_s
      end
    end

    def respond(status, type, body) = [status, { "content-type" => "#{type}; charset=utf-8", "content-length" => body.bytesize.to_s, "etag" => %(W/"#{body.hash.abs.to_s(16)}") }, [body]]
    def not_found = respond(404, "text/plain", "not found")
  end
end

app = TinyApp::App.new
session = {}
paths = ["/posts", "/posts.json", "/up", "/posts/7", "/posts/new?post[title]=a+b&post[author]=x%26y", "/posts?tag=ruby&sort=title&per=10", "/posts/99", "/nope"]
bytes = 0
statuses = Hash.new(0)
6000.times do |i|
  path, query = paths[i % paths.size].split("?", 2)
  status, headers, body = app.call("REQUEST_METHOD" => "GET", "PATH_INFO" => path, "QUERY_STRING" => query, "rack.session" => session, "HTTP_HOST" => "example.test")
  statuses[status] += 1
  bytes += headers["content-length"].to_i
  body.each { |part| part.size }
end
puts "#{statuses.sort.map { |s, n| "#{s}: #{n}" }.join(", ")}; #{bytes} bytes"
