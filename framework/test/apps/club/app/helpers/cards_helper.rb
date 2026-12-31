# What a page says of itself is put away by the page and read by what is written after it.
module CardsHelper
  def card(picture: nil, name: nil, small: nil)
    @card = (@card || {}).merge({ picture:, name:, small: }.compact)
    nil
  end
  def article_card(article, size)
    word = "#{size}:#{article.id}"
    card(picture: -> { "#{word}/#{article.comments.size}/#{article.title}" if article.id.odd? }, name: article.title)
  end
  def image_word(word, article) = "#{word} #{article&.title || "nothing"}"
  def revealed(html)
    fragment = Nokogiri::HTML5.fragment(html.to_s)
    fragment.css(".quiet, .veil").each(&:remove)
    fragment.text.squish
  end
  def revealed_or(html, other)
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(other ? ".loud" : ".quiet").each(&:remove)
    fragment.text
  end
  PAGES_HERE = { articles: "Articles", root: "Home" }.freeze
  def pages_but(except: nil) = PAGES_HERE.except(except).map { |k, w| [ k, w ] }
  def list_words(first, *more) = [ first, *more ].join("+")
  def keeps_pages? = controller.respond_to?(:perform_caching) && controller.perform_caching
  def card_lines
    card = @card || {}
    picture = (card[:picture].respond_to?(:call) ? card[:picture].call : card[:picture]).presence
    safe_join([ tag.b(picture || "no picture"), tag.i(card[:name] || "no name"), tag.u(card[:small] ? "small" : "large"), tag.s(card.key?(:picture).to_s) ], "\n")
  end
end
