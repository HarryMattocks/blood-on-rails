# A form shown to everyone carries nobody's token.
module FramedHelper
  def for_everyone
    was, @for_everyone = @for_everyone, true
    yield
  ensure
    @for_everyone = was
  end

  MARKS = { loud: { box: "loud", label: "sr-only", wide: true }, plain: { box: "plain" }, wide: { box: "wide", icon: nil, wide: 3 } }.freeze
  def marked(look, text)
    mark = MARKS.fetch(look)
    tag.span(text, class: mark[:label], title: mark[:wide], hidden: mark[:wide], data: { box: mark[:box], wide: mark[:wide] }, aria: { label: mark[:label] })
  end
  def money(code) = format("%s%.2f", Rails.application.config_for(:money).fetch(:signs).to_h { |k, v| [ k.to_sym, v ] }.fetch(code), 9.99)

  def row_of(label, items, wide: false, **options)
    options[:data] = { controller: "row" }.merge(options[:data] || {}) if wide
    tag.nav(class: class_names("row", options.delete(:class), "is-wide": wide), aria: { label: label }, **options) { safe_join(items) }
  end

  def kept_by_hand(articles)
    names = articles.map { |a| controller.combined_fragment_cache_key(cache_fragment_name(a)) }
    found = controller.perform_caching && names.any? ? controller.cache_store.read_multi(*names) : {}
    safe_join(articles.map do |a|
      name = cache_fragment_name(a)
      key = controller.combined_fragment_cache_key(name)
      next found[key].html_safe if found.key?(key)
      html = capture { tag.b(a.title) }
      controller.write_fragment(name, html, { expires_in: 60 })
      html
    end)
  end

  def apart(text)
    caps = text.to_s.match(/(\w)(\w)(\w)?/)&.captures
    a, b, = caps
    c, *d = caps
    e, = caps
    *f, g = caps
    h, (i, j), = [ 1, [ 2, 3 ], 4 ]
    [ a, b, c, d, e, f, g, h, i, j ].inspect
  end

  def sums(n)
    ids = Set.new([ 1, n.to_i ])
    [ Math.log10(1 + n.to_i.abs), Math.log(2.5), Math.log2(n.to_i.abs + 1), 0.5 * Math.log10(10.0), number_with_delimiter(n && n.to_i * 1234), number_with_delimiter(nil),
      Article.where(id: ids).order(:id).pluck(:id), Article.where.not(id: ids).count, Article.where(id: Set.new).count, Article.where(id: few).count ].inspect
  end
  def few = @few ||= Set.new([ 1, 2 ])
  def talked_of(article, comment) = (article || comment).then { |x| x ? x.to_sgid(for: "talk", expires_in: nil).to_s.size : 0 }

  # What a reader wrote, as a word or as a piece of the page: a word is escaped wherever it is put.
  def said(text, plain) = plain ? text : tag.u(text)
  def saying(text, plain)
    said = said(text, plain)
    list = [ said, text, tag.i(text) ]
    buffer = tag.b("b") + said
    both = "<i>".html_safe + said + text
    safe_join([ t("framed.said_html", who: said), t("framed.said", who: said), t("framed.said_html", who: plain ? nil : 3), buffer, both, content_tag(:p, said, title: said),
      link_to(said, "/a", title: said), safe_join(list, said), tag.p { said }, (plain ? nil : said), t("framed.many_html", count: plain ? 1 : 2, who: said) ], "|")
  end

  def zone_of(time) = time.respond_to?(:time_zone) ? "zoned" : "plain"
  def picked(video, eager)
    options = eager ? { loading: "eager", fetchpriority: ("high" if @join) }.compact : { loading: "lazy" }
    image_tag "/icon.png", { alt: "", width: 3 }.merge(options)
  end
  def sorted_out(article, comment, mode)
    things = [ article, comment, nil, article ]
    one = mode ? article : comment
    [ things.grep(Article).map(&:id), things.grep(Comment) { |c| c.id + 1 }, [ article ].compact.grep(Article).size, one&.then { |o| "#{one.model_name.param_key}_#{one.id}" },
      Zlib.crc32("#{article&.id}:2026") % 1000 / 1000.0, zone_of(nil), article&.spaced,
      t(mode ? "framed.kinds.#{mode}" : "framed.kinds.soft", default: "") ].inspect
  end

  def court(name)
    case name.to_s.strip
    when /\AGC\z/i, /\AGlass Court\z/ then "glass"
    when /\AGC\s*(\d+)\z/i, /\AGlass Court (\d+)\z/ then "glass #{$1}"
    when /\AC(?:ourt)?\s*(\d+)\z/i, /\A(\d+)\z/, "none", /(x)(y)?/ then "court #{$1} #{$~ && $~[0]}"
    else "other #{$1.inspect}"
    end
  end

  def drawn(kind)
    base = { alt: "", srcset: (kind ? { "/a.png" => "1x", "/b.png" => "2x" } : nil), width: 4 }
    more = kind == "loud" ? { loading: "lazy", width: 9 } : {}
    more = more.merge(style: "x: y") if @join
    image_tag "/c.png", base.merge(more)
  end
  def stacked(text, more)
    tag.div(class: "stack") do
      concat tag.b(text)
      concat text
      concat tag.i(more) if more
    end
  end
  def host_of(value) = URI.parse(value).host
  def plain_of(text, html) = strip_tags(html ? tag.b(text) : text)

  def sized(label:, size: 3, mark: "none", more: nil) = "#{label.inspect} #{size.inspect} #{mark.inspect} #{more.inspect}"
  def sizes(big)
    one = big ? { label: "a", size: 9 } : { label: "b", mark: "m", more: 1 }
    [ sized(**one), sized(label: "c", **(big ? { size: 1 } : {})), sized(**(big ? { label: "d", size: nil } : { label: "e" })) ].join(";")
  end

  def same_days(comment, day)
    at = comment.created_at
    [ at.to_date == day, day == at.to_date, at.to_date != day, at == at, at == comment.reload.created_at, day == nil, at.to_date == nil, [ day, nil ].include?(at.to_date), at.to_date == "x",
      at.to_date == at, comment.updated_at == at, { at.to_date => 1 }[day], [ at.to_date, day ].uniq.size ].inspect
  end

  def some_of(article, none) = none ? Comment.none : article&.comments&.where&.not(id: nil)
  def there(article)
    lists = [ some_of(article, true), (Comment.none if @join), (article.comments.order(:id) if article) ]
    found = Found.new(names: article ? [ "a" ] : [], why: nil)
    maybe = article ? found : nil
    [ lists.map(&:present?), lists.map(&:blank?), found.blank?, found.present?, maybe.present?, maybe.blank?, (Comment.none.presence || "none"), Found.new(names: [], why: 1).presence.nil?,
      ({} if @join).blank?, ([] unless @join).blank?, ({ a: 1 } if @join).present?, 0.blank?, article&.created_at.blank?, Set.new.blank? ].inspect
  end

  def dots_of(*parts, as: :span, class: nil)
    parts = parts.flatten.compact_blank
    return if parts.empty?
    content_tag(as, class: [ "dots", binding.local_variable_get(:class) ].compact) { tag.span(safe_join(parts.map { tag.span(_1) }), class: "in") }
  end
  def by_day(articles, day)
    rounds = articles.flat_map(&:comments).select { _1.created_at.to_date == day }.sort_by { _1.article_id.to_i }.map(&:body).compact_blank.uniq
    [ dots_of((day ? l(day, format: "%b %-d") : "tbc"), *rounds.map { |r| r.first(3) }), articles.flat_map(&:comments).size, dots_of("a", nil, [ "b", nil ], class: "c"), rounds.size ]
  end

  def shown(name, **options)
    options = options.merge(loading: "lazy").except(:title) if @for_everyone
    image_tag "/icon.png", { alt: name, width: 3, srcset: nil }.merge(options)
  end
  def ways(to) = safe_join([ link_to("a", to, { class: "a" }.merge(title: "t")), link_to(to, { id: "b" }) { "b" }, content_tag(:i, "c", { class: "c" }), link_to("d", to, nil) ])

  # Pairs whose second half may be missing further on, pairs of pairs, and hashes of lists: each starts out narrower.
  def trail(article, more)
    crumbs = [ [ "Club", "/" ] ]
    crumbs << [ article.title, more.presence ] if article
    stops = { "a" => [ "x" ] }
    stops[more] = [ nil, "y" ] if more.present?
    pairs = [ [ 1, [ "one" ] ] ]
    pairs << [ 2, [ more.presence, "two" ] ]
    safe_join([ crumbs.each_with_index.map { |(name, at), i| "#{i}:#{name}@#{at.inspect}" }.join(" "), stops.map { |k, v| "#{k}=#{v.map(&:inspect).join("+")}" }.join(" "),
      pairs.map { |n, words| "#{n}#{words.compact.join}" }.join(" ") ], "|")
  end

  def read_aloud(html) = Nokogiri::HTML5.fragment(html).text.squish
  def read_quietly(html)
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(".aside, .quiet").each(&:remove)
    fragment.text
  end

  private
    def token_tag(token = nil, form_options: {})
      @for_everyone ? "".html_safe : super
    end
end
