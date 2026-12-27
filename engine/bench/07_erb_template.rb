# ERB-style rendering with helpers and <<
module ErbView
  module Helpers
    def h(str)
      s = str.to_s
      if s.include?("&") || s.include?("<") || s.include?(">") || s.include?("\"")
        s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub("\"", "&quot;")
      else
        s
      end
    end

    def tag(name, attrs, body)
      buf = +"<" << name
      attrs.each do |k, v|
        buf << " " << k.to_s << "=\"" << h(v) << "\""
      end
      buf << ">" << body << "</" << name << ">"
    end

    def link_to(text, href, css = "link")
      tag("a", { href: href, class: css }, h(text))
    end
  end

  class Item
    attr_reader :id, :title, :kind, :active
    def initialize(id, title, kind, active)
      @id = id
      @title = title
      @kind = kind
      @active = active
    end
  end

  class Page
    include Helpers
    CSS = { a: "badge-a", b: "badge-b", c: "badge-c" }

    def initialize(title, items)
      @title = title
      @items = items
    end

    def render
      _erbout = +"<!doctype html><html><head><title>"
      _erbout << h(@title)
      _erbout << "</title></head><body><h1>"
      _erbout << h(@title)
      _erbout << "</h1><ul>\n"
      @items.each do |item|
        _erbout << "<li class=\""
        _erbout << (CSS[item.kind] || "badge-other")
        _erbout << (item.active ? " active" : "")
        _erbout << "\">"
        _erbout << link_to(item.title, "/items/#{item.id}")
        _erbout << " <span>#"
        _erbout << item.id.to_s
        _erbout << "</span></li>\n"
      end
      _erbout << "</ul></body></html>"
      _erbout
    end
  end
end

kinds = [:a, :b, :c]
items = []
40.times do |i|
  title = i % 5 == 0 ? "Item <#{i}> & \"co\"" : "Item #{i}"
  items << ErbView::Item.new(i, title, kinds[i % 3], (i & 1) == 0)
end
page = ErbView::Page.new("Catalog & Listings", items)

def run_erb(page, n)
  total = 0
  n.times { total += page.render.bytesize }
  total
end

runs = (ENV["BENCH_RUNS"] || 3).to_i
run_erb(page, 20)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_erb(page, 3_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
