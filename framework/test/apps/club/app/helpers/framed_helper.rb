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

  def nil_keys(articles, one)
    by = one ? { nil => articles } : articles.group_by { |a| a.id.odd? ? a.id : nil }
    kinds = articles.group_by { |a| a.title.to_s.include?("1") ? "one" : nil }
    counts = { nil => 1, "a" => 2 }
    counts[nil] += 5
    [ by.map { |k, list| [ k, list.size ] }, by.keys.size, by.fetch(nil, []).size, by[nil]&.size, by.key?(nil), kinds.fetch(nil, []).map(&:id), kinds[nil].nil?, kinds.fetch("one", nil)&.size,
      counts[nil], counts["a"], counts.key?(nil), counts.sum { |_, v| v }, { nil => "x" }[nil], { nil => 1 }.size, { "b" => 1 }[nil], counts.except(nil).size, { nil => 2 }.any? ].inspect
  end

  def nil_query(word) = ({ word.presence => "a b", "z" => word, "c" => nil }.to_query if word.present?)

  def kinds_beside(a, b) = [ a&.class&.name, b&.class&.name, a&.class&.polymorphic_name, b&.class&.polymorphic_name, b&.class&.name&.downcase ].inspect
  def ends_of(x) = [ x.clamp(0, 1), x.clamp(0, 1).round(3), x.clamp(0.5, 14).round(1), x.clamp(1, 2.5), x.clamp(..3), x.clamp(0, nil), x.clamp(0.0, 1.0), x.between?(0, 2.hours.to_i) ].inspect

  def told_of(articles)
    size = ActiveSupport::Notifications.instrument("count.club", size: articles.size) { articles.sum(&:id) }
    ActiveSupport::Notifications.instrument("nothing.club")
    size
  end

  def whole_in_text(list, hash, some)
    [ "#{list}", list.to_s, "a #{hash} b", hash.to_s, "#{some}", "#{(list if some)}", "#{some ? list : "none"}" ].join("|")
  end
  def merged_over(some)
    more = { c: some ? "3" : "5", a: "4" } unless params[:kind] == "never"
    { a: "1", b: "2" }.merge(more).map { |k, v| "#{k}#{v}" }.join
  end
  def same_kinds(text)
    h = JSON.parse(text)
    alt = h["n"] ? h["b"] : "x"
    [ h["a"] == h["b"], h["a"] == h["zz"], h["zz"] == h["yy"], h["a"] != h["c"], h["a"] == alt, h["l"] == h["l2"], 1.5.between?(1, 2), 2.5.between?(0.5, 2.0) ].inspect
  end
  def picture_of(some)
    h = JSON.parse('{"p": "https://pictures.example.com/x.png"}')
    image_tag(some ? h["p"] : "https://pictures.example.com/y.png", alt: "")
  end

  def here_with(over = {})
    state = request.query_parameters.slice("kind", "n", "z").merge(over.stringify_keys).compact_blank
    [ url_for(state.merge(only_path: true)), url_for(only_path: true, kind: params[:kind].presence, n: 3, "b c": "d&e"), url_for(only_path: false, z: "1") ].join(" ")
  end
  def swapped(name, list) = here_with(name => list.join(",").presence)

  class Tallied
    attr_reader :said
    def initialize(count:, since:, names: nil, tone: "plain", extra: nil)
      @said = [ count.to_i, since, Array(names), tone, extra ].inspect
    end
  end
  def tallied(articles)
    kept = Rails.cache.fetch("club/tallied/v1", expires_in: 1.hour) { { count: articles.size, since: articles.first&.created_at&.year, names: articles.first(2).map(&:title) } }
    [ Tallied.new(**kept).said, Tallied.new(**{ count: 1, since: nil }.merge(@join ? { tone: "loud" } : {})).said, Tallied.new(**kept.merge(extra: "x")).said ].join
  end

  def starts_as(article)
    made = article&.created_at&.to_date
    return "never" unless made
    [ "from", *made.then { |d| [ d.year, d.month, d.day ] } ].join("-") + Time.zone.local(*made.then { |d| [ d.year, d.month, d.day ] }).iso8601
  end

  # One hash for answers of every kind, each under its name.
  class Kept
    def initialize(articles, first = nil)
      @articles = articles
      @memo = first ? { first: first, size: 7 } : {}
    end
    def size = memo(:size) { count!; @articles.size }
    def first = memo(:first) { count!; @articles.first }
    def none = memo(:none) { count!; nil }
    def titles = memo(:titles) { count!; @articles.map(&:title).first(size.clamp(0, 2)) }
    def late = (@others ||= {})[:late] ||= size + 1
    def early = (@others[:early] ||= "e") + @others.key?(:late).to_s
    def said = [ size, size, first&.title, first&.id, none, none, titles, titles.size, late, late, early, @count ].inspect

    private
      def count! = @count = @count.to_i + 1
      def memo(key)
        @memo ||= {}
        return @memo[key] if @memo.key?(key)
        @memo[key] = yield
      end
  end
  def kept_apart(articles) = [ Kept.new(articles).said, Kept.new([]).said, Kept.new([], articles.last).said ].join

  def small_things(articles)
    ends = Time.zone.local(2026, 1, 10, 7, 30) - Time.zone.local(2026, 1, 8)
    [ (ends / 1.day).floor, (ends / 1.minute).floor, CGI.escape("a b/é&"), [ 1, 2, 3, 4 ].rotate(-1), [ 1, 2, 3 ].rotate, articles.map(&:id).rotate(7).size, [ Date.new(2026, 1, 2) ],
      articles.group_by { |a| a.id.odd? }.sort_by.with_index { |(odd, list), i| [ odd ? 0 : 1, i ] }.map { |odd, list| [ odd, list.size ] }, Article.order(:id).first!.id ].inspect
  end

  def tagged_with(word, some) = some ? { tone: "soft" } : { tone: "hard", sub: "for #{word}" }

  def found_by(some)
    kept = { chip: ("x" if some), ids: Article.order(:id).first(2).map(&:id), names: [ [ "a", "b" ] ], one: 1 }
    [ Article.where(id: kept[:ids]).order(:id).map(&:id), Article.where(id: kept[:one]).count, Article.where.not(id: kept[:ids]).order(:id).ids.size, Article.where(title: kept[:none]).count ].inspect
  end

  def again(text)
    h = JSON.parse(text)
    [ h["all"].map { |e| [ e["a"], e["b"] ] }.to_json, h["all"].to_json, { x: h["one"], y: h["none"] }.to_json, h["one"].to_json ].join(" ")
  end

  def card_loading(some)
    return { loading: "lazy" } unless some
    { loading: "eager", fetchpriority: ("high" if params[:n]) }.compact
  end
  def pictured(word, size: 3, **options) = tag.i(word, **{ width: size, alt: "" }.merge(options))
  def hidden_card(some, off, **options)
    options = card_loading(some).merge(options)
    options = options.merge(loading: "none", title: "off").except(:fetchpriority) if off
    pictured("c", **options) + options.keys.join("+") + options[:fetchpriority].inspect
  end
  def cards_of(some) = hidden_card(some, false) + hidden_card(some, params[:kind].present?, class: "x") + hidden_card(true, params[:n].present?, fetchpriority: "low") + pictured("a", **card_loading(some)) + pictured("b", size: 4, **card_loading(some)) + card_loading(some).size.to_s + card_loading(some).map { |k, v| "#{k}=#{v}" }.join(",") + card_loading(some).to_a.inspect + card_loading(some).transform_values(&:upcase).keys.join("+")
  def latest_of(articles, some)
    at = ->(a) { [ a.created_at, (a.updated_at.in_time_zone("Asia/Tokyo") if some) ].compact.max || Time.at(0) }
    [ articles.sort_by { |a| [ -at.(a).to_f, a.id ] }.map(&:id), [ Time.at(0), articles.first&.created_at ].compact.max == articles.first&.created_at ].inspect
  end

  def last_signs(text) = [ text.rindex(/[.!?](?=\s)/), text.rindex(/z/), text[0, 9].rindex(/\w+/), [ "a" ].html_safe?, Comment.joins(:article).order(:id).limit(3).pluck("articles.title", "comments.id") ].inspect

  def deep_links(some)
    scope = { "season" => "2024 25", "none" => nil, "who" => (some ? [ "a b", "c" ] : "x") }
    [ articles_path(q: "z", scope: scope, ids: [ 3, 1 ]), articles_path(scope: scope.except("who", "none", "season")), articles_path(scope: { b: 1, a: { c: "d" } }, scopf: 1, ids: []), framed_path("open", scope: scope) ].join(" ")
  end

  WIDTHS = { small: 100, large: 900 }.freeze
  def widths_of(article) = WIDTHS.to_h { |name, width| [ "#{article&.id}-#{name}", width * 2 ] }.merge("x" => 1).inspect
  def handed_over(articles)
    a, b = articles.first(2)
    return "none" unless b
    said = Comment.where(article_id: a.id).order(:id).to_a
    b.association(:comments).tap { _1.target = said }.loaded!
    fill = { 1 => "a" }
    fill.reverse_merge!((articles.any? ? { 2 => "b", 1 => "z" } : nil))
    [ b.comments.map(&:id) == said.map(&:id), fill ].inspect
  end

  # A block's own name that is given another value on one path only.
  def split_some(given)
    given.to_h do |key, v|
      v = v.to_s.split(",").compact_blank if key != "one" && v.is_a?(String) && v.include?(",")
      [ key, v.is_a?(Array) ? v.map(&:upcase) : v.to_s ]
    end
  end
  def moved_names(some)
    texts = [ "a", "", "ccc" ].map { |t| t = "none" if t.empty?; t + "!" }
    sums = [ 1, 2, 3 ].map { |n| n = n * 10 if n.odd? && some; n += 1; n }
    pairs = [ [ "k", nil ], [ "l", 2 ] ].map { |k, n| n ||= 7; k = k.upcase if n > 5; "#{k}#{n}" }
    inner = [ "x", "y" ].map { |w| [ 1, 2 ].each { |i| w = "#{w}#{i}" if i == 2 }; w }
    [ split_some({ "one" => "a,b", "two" => "c,d", "three" => "e", "four" => "" }), split_some({ "two" => [ "f", "g" ], "one" => "h" }), texts, sums, pairs, inner ].inspect
  end

  FROM = "from"
  # Over a route's own helper, which super reaches.
  def framed_path(how = nil, *args, **options)
    return super unless how == "text"
    super(how, *args, FROM => 1, **options)
  end
  def links_over = [ framed_path("open"), framed_path("text"), framed_path("text", x: 2), framed_path("open", y: "z"), Rails.application.routes.url_helpers.framed_path("text") ].join(" ")
  def empty_choices(names) = names.map { |k| { "a" => "1", "b" => nil }.merge({ k => nil }).inspect + { k => nil }.merge("z" => 1).inspect }.join

  # Of a route's own name, and not what the route's helper gives.
  def answers_url(over = {}) = "own:#{over.map { |k, v| "#{k}=#{v}" }.join(",")}"

  def taken_from(some)
    @left_over = Article.order(:id).first(4).to_a
    @left_over -= Article.order(:id).first(some ? 2 : 1)
    [ @left_over.size, [ "a", :b ].is_a?(Array), [ "a", 1 ].then { |x| case x when Article then 1 when Array then 2 end } ].join(",")
  end

  # What a query in a query gives goes with it: under a name, after more conditions, out of a method.
  def said_ids = Comment.where("comments.id > ?", 0).select(:article_id)
  def within(some)
    named = Comment.select(:article_id)
    later = Comment.select(:article_id).where.not(body: nil).order(:id)
    either = some ? Comment.where(id: 1..3).select(:article_id) : Comment.none.select(:article_id)
    whole = Comment.where(id: 1..3)
    [ Article.where(id: named).order(:id).ids, Article.where(id: later).order(:id).ids, Article.where(id: said_ids).order(:id).ids, Article.where(id: either).order(:id).ids, Article.where.not(id: named).order(:id).ids,
      Article.where(id: whole).order(:id).ids ].inspect + " #{later.to_sql} #{Comment.select(:id, :article_id).where(id: 1).to_sql}"
  end

  # A pair that comes out of the cache with nothing to say what it is, and one out of JSON.
  def pairs_kept(some)
    Rails.cache.write("club/pair", [ { "a" => [ { value: 1 } ] }, 2 ], expires_in: 1.hour)
    facets, total = (Rails.cache.read(some ? "club/pair" : "club/none") || [ { "b" => 1 }, 3 ])
    only, more = Rails.cache.read("club/pair")
    one, two = JSON.parse('{"p": [1, "x"], "q": 5}')["p"]
    five, none = JSON.parse('{"p": [1, "x"], "q": 5}')["q"]
    [ facets.is_a?(Hash), total, only.is_a?(Hash), more, one, two, five, none ].map(&:to_s).join(",")
  end

  def asked_beside = request.query_parameters.select { |key, value| value.is_a?(String) && !request.path_parameters.key?(key.to_sym) }.keys.sort.join(",")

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

  # What a hash has, gone over by its values, its keys or its pairs with the block further on.
  def gone_over(articles)
    by = articles.index_by(&:id)
    sizes = { "a" => 1, "b" => 2 }
    last = by.each_value.find { |a| a.id == 2 }&.title
    [ last, sizes.each_key.map(&:upcase).join, sizes.each_value.map { |n| n + 1 }.join, sizes.each.with_index.map { |(k, n), i| "#{k}#{n}#{i}" }.join, FramedCount.new(articles).then { |c| "#{c.words} #{c.first&.size} #{c.odd.inspect} #{c.once} #{c.once} #{c.anew} #{c.once} #{c.odd}" } ].join(" ")
  end

  # Markup as a text to be read, not drawn; and nothing, a list and a hash as lists.
  def told(articles)
    shown = tag.b("a", title: "b").to_str
    kept = { "a" => 1 } if articles.size > 1
    none = { "a" => 1 } if articles.size > 99
    safe_join([ shown, tag.iframe(src: "/", allowfullscreen: true, inert: true, loop: false, itemscope: articles.any?), tag.video(muted: true, playsinline: true), tag.i("x").to_s, text_area_tag(:code, tag.b("y").to_str), kept.to_a.inspect, none.to_a.inspect, (articles if articles.size > 99).to_a.size, [ *none.to_a, *kept.to_a ].size ], " ")
  end

  # A drawing by its name or as it is given: the name stands for the drawing from its second line on.
  DRAWINGS = { dot: '<circle r="2"/>', line: '<path d="M0 0h4"/>' }.freeze
  def drawn(paths, label: nil)
    paths = DRAWINGS.fetch(paths) if paths.is_a?(Symbol)
    tag.svg(paths.html_safe, viewBox: "0 0 4 4", role: (label ? "img" : nil))
  end

  # What a page has looked up already, kept in a helper's own hash and filled by another helper; and many things
  # written to the cache at once and read back.
  def notes_on(articles)
    look_up(articles.first(1))
    look_up(articles)
    Rails.cache.write_multi(articles.to_h { |a| [ "note/#{a.id}", [ { title: a.title, size: a.title.size } ] ] }, expires_in: 1.minute)
    kept = Rails.cache.read_multi(*articles.map { |a| "note/#{a.id}" })
    articles.map { |a| looked_up.fetch(a.id, []).join("+") }.join(" ") + " #{articles.sum { |a| a.title.sum % 6 }} #{"é~".sum} #{looked_up.size} #{Array(kept["note/#{articles.last.id}"]).size}"
  end

  def look_up(articles)
    articles = articles.reject { |a| looked_up.key?(a.id) }
    looked_up.merge!(articles.to_h { |a| [ a.id, [ a.title, a.title.size.to_s ] ] }) if articles.any?
  end

  def looked_up = @looked_up ||= {}

  # Readers named by a list of names.
  class FramedCount
    FIELDS = %i[words first odd].freeze
    attr_reader(*FIELDS)
    # Worked out once, and once more after it was taken away.
    def once
      return "kept #{@once.inspect}" if defined?(@once)
      @once = nil
      "made"
    end
    def anew
      remove_instance_variable(:@once) if defined?(@once)
      @odd = 1
      once
    end
    def initialize(articles) = (@words, @first, @odd = articles.sum { |a| a.title.split.size }, articles.first&.title, nil)
  end

  private
    def token_tag(token = nil, form_options: {})
      @for_everyone ? "".html_safe : super
    end

    # CLUB_TOKENLESS=1: forms carry no token at all (a club whose forgery protection would read only a header).
    if ENV["CLUB_TOKENLESS"] == "1"
      def token_tag(*) = ""
    end
end
