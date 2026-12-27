# Template-rendering style loop: ivars, calls, blocks, hashes, constants, strings.
module View
  TAG_OPEN = "<li class=\""
  TAG_MID = "\">"
  TAG_CLOSE = "</li>\n"

  class Item
    attr_reader :id, :name, :kind
    def initialize(id, name, kind)
      @id = id
      @name = name
      @kind = kind
    end
  end

  class Renderer
    CLASSES = { "a" => "item-a", "b" => "item-b", "c" => "item-c" }

    def initialize(items)
      @items = items
    end

    def render
      out = +"<ul>\n"
      @items.each do |item|
        cls = CLASSES[item.kind] || "other"
        out << TAG_OPEN << cls << TAG_MID << item.name << " #" << item.id.to_s << TAG_CLOSE
      end
      out << "</ul>"
      out
    end
  end
end

kinds = ["a", "b", "c"]
items = []
i = 0
while i < 100
  items << View::Item.new(i, "row_#{i}", kinds[i % 3])
  i += 1
end

r = View::Renderer.new(items)
total = 0
i = 0
while i < 2000
  total += r.render.bytesize
  i += 1
end

puts total
