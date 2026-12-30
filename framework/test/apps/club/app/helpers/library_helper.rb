# What the library's pages ask of Action View: joining what is HTML with what is not, blocks that give their
# content by their value, and a text that is HTML only sometimes.
module LibraryHelper
  SEP = " · "

  def dotted(*parts) = safe_join(parts.flatten.compact, SEP)
  def pill(text, strong: false) = strong ? tag.strong(text) : text

  def book_line(book)
    tag.li(class: "book") do
      next tag.em(book.title) if book.long?
      book.title
    end
  end

  def boxed(title, tone: nil)
    content_tag(:section, class: [ "box", tone ].compact.join(" ")) do
      tag.h2(title) + tag.p(yield)
    end
  end
end
