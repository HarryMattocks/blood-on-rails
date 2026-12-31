# The club's figures: each asks the database in a way of its own.
class ReportsController < ApplicationController
  allow_unauthenticated_access
  skip_forgery_protection only: :touch # counted from other sites

  def show
    @lines = []
    since = params[:since].present? ? Date.new(2020, 1, 1) : nil
    case params[:what].to_s
    when "joined"
      @lines.concat(Article.joins(:comments).distinct.order(:id).map(&:title))
      @lines.concat(Article.left_joins(:comments).where(comments: { id: nil }).order(:id).pluck(:title))
      @lines << Article.joins(:comments).minimum("comments.created_at")&.year.to_s << Comment.joins(:article).maximum("articles.title").to_s << Comment.joins(:article).maximum("comments.id").to_s << Comment.joins(:article).where(id: 0).minimum("articles.id").inspect
      @lines.concat(Article.where.missing(:comments).order(:id).ids.map(&:to_s))
      @lines.concat(Comment.joins(article: :user).where(articles: { status: :published }).order(:id).map(&:author))
    when "not"
      @lines.concat(Article.where.not(status: :published).order(:id).map(&:title))
      @lines.concat(Article.where.not(status: [ :published, :archived ]).order(id: :desc).map(&:title))
      @lines.concat(Article.where.not(published_at: nil).order(:id).pluck(:id).map(&:to_s))
    when "among"
      ids = params[:ids].to_s.split(",").map(&:to_i)
      @lines.concat(Article.where(id: ids).order(:id).map(&:title))
      @lines << Article.where.not(id: ids).count.to_s
      @lines.concat(Article.where(id: [ 1, 2, 3 ], status: [ nil, 1 ]).order(:id).map(&:title))
    when "between"
      @lines.concat(Article.where(id: 2..4).order(:id).map(&:title))
      @lines.concat(Article.where(id: 2...4).order(:id).map(&:title))
      @lines << Article.where(id: 5..).count.to_s << Article.where(id: ..5).count.to_s
      @lines << Article.where(created_at: 1.day.ago..).count.to_s if since
    when "within"
      @lines.concat(Comment.where(article_id: Article.published.select(:id)).order(:id).map(&:author))
      @lines.concat(User.where(id: Article.where(status: :draft).select(:user_id)).order(:id).map(&:name))
      @lines << User.where.not(id: Article.select(:user_id)).count.to_s
      @lines.concat(Article.where(user: User.order(:id).first).order(:id).map(&:title))
    when "or"
      @lines.concat(Article.where(id: 1).or(Article.where(status: :draft)).order(:id).map(&:title))
      @lines.concat(Article.published.merge(Article.where(user_id: 1)).order(:id).map(&:title))
      @lines.concat(Article.joins(:user).merge(User.where(id: 2)).order(:id).map(&:title))
    when "sums"
      @lines << Article.maximum(:id).to_s << Article.minimum(:id).to_s << Article.sum(:views).to_s
      @lines << Article.where(id: 0).maximum(:id).inspect << Article.where(id: 0).sum(:views).to_s
      @lines << Article.distinct.count(:user_id).to_s << Article.order(:id).limit(3).count.to_s << Article.none.count.to_s
    when "there"
      @lines << Article.exists?.to_s << Article.exists?(id: params[:id]).to_s << Article.exists?(params[:id].to_i).to_s
      @lines << Article.where(id: 0).any?.to_s << Article.where(id: 0).empty?.to_s << Article.published.none?.to_s
    when "plucked"
      Article.order(:id).limit(5).pluck(:id, :title, :published_at).each { |id, title, at| @lines << "#{id} #{title} #{at ? "out" : "not out"}" }
      @lines << Article.order(:id).pick(:title).to_s << Article.where(id: 0).pick(:title).inspect
      @lines << Article.order(:id).limit(4).pluck(:status).inspect
    when "ends"
      @lines << Article.first(2).map(&:id).inspect << Article.order(id: :desc).take(2).map(&:id).inspect
      @lines << Article.last.id.to_s << Article.order(title: :desc).first.title
      @lines << Article.reorder(id: :desc).order(:title).first.id.to_s << Article.order(:title).unscope(:order).order(:id).first.id.to_s
    when "through"
      User.order(:id).each { |u| @lines << "#{u.name}: #{u.received.order(:id).map(&:author).join(", ")} (#{u.received.count})" }
    when "grouped" then grouped
    when "asked" then asked
    when "same_thing" then same_thing
    when "stripped" then @lines << helpers.strip_tags(params[:text].to_s) << (helpers.strip_tags(params[:text]) || "nothing").length.to_s << Nokogiri::HTML5.fragment(params[:text].to_s).text << [ "%{a} of %{b}", "100%% %{b}" ].map { |shape| format(shape, a: 1, b: params[:what].size) }.join("|")
    when "away" then redirect_to articles_path and return
    when "bare" then render plain: "bare" and return
    when "json" then render json: { bare: true } and return
    when "boards" then boards
    when "zone" then zone(params[:z].to_s, Time.at(params[:at].to_i).utc)
    when "written"
      @lines.concat(Article.where("id > :low AND id < :high", low: 1, high: 5).order(Arel.sql("LOWER(title) DESC, id")).map(&:title))
      @lines.concat(Article.where("title LIKE ? OR views > ?", "%#{params[:q]}%", 10).order("id DESC").limit(5).map(&:title))
      @lines.concat(Article.where.not("id > ?", 3).order(:id).map(&:title))
    else
      head :not_found and return
    end
    render plain: @lines.join("\n")
  end

  # What is in a column that holds JSON.
  private def boards
    Board.open_on(Date.new(2026, 12, 31)).order(:id).each do |board|
      @lines << "#{board.name}: #{board.colour}, #{board.columns.size} columns"
      board.columns.each_with_index do |column, i|
        @lines << "#{i + 1}. #{column["title"]} #{column["cards"].to_i} #{column["wide"] ? "wide" : "narrow"} #{column["note"].presence || "no note"} #{column.key?("note")}"
        @lines << Array(column["tags"]).join("|") if column["tags"]
      end
      layout = board.layout
      next @lines << "nothing drawn" if layout.blank?
      @lines << layout.keys.join(",") << (layout["pinned"] == true).to_s << (layout["size"] == 4).to_s << layout.fetch("shape", "square") << layout[:paint].inspect
      @lines << layout["columns"].is_a?(Array).to_s << (layout["score"].is_a?(Integer) ? layout["score"] + 1 : "none").to_s
      layout["paint"]&.each { |k, v| @lines << "#{k}=#{v}" }
      @lines << board.opened_on.strftime("%-d %B %Y") << board.opened_on.year.to_s << board.opened_on.next_day.iso8601
    end
    boards = Board.order(:id).to_a
    boards.each_with_index { |b, i| b.seen = "seen #{i}" if i.odd? }
    2.times { boards.each { |b| @lines << "#{b.initial}#{b.initial} #{b.shade.inspect} #{b.seen.inspect} #{b.reload.seen.inspect}" } }
    @lines << Board.where(opened_on: nil).count.to_s << Board.where(opened_on: Date.new(2026, 2, 3)).pick(:name).to_s << Board.maximum(:opened_on).to_s
  end

  # What is asked of the request itself, and hashes that change on one path.
  private def asked
    request.env["club.counted"] = true if params[:count].present?
    request.env["club.note"] = "n#{params[:count]}"
    @lines << (request.env["club.counted"] == true).to_s << request.env["club.note"] << request.env["club.none"].inspect << request.get_header("HTTP_X_CLUB_TOKEN").inspect
    @lines << request.xhr?.to_s << (request.format == Mime::ALL).to_s << (request.format == :html).to_s << request.query_parameters.empty?.to_s << request.query_parameters.size.to_s
    kept = request.query_parameters.reject { |key, value| value.to_s.strip.empty? || (key == "page" && value == "1") }
    @lines << kept.map { |k, v| "#{k}:#{v}" }.join("|") << (kept.empty? ? request.path : "#{request.path}?#{kept.to_query}")
    @lines << marked(:plain).inspect << marked(:loud, size: "big", class: "own").inspect << marked(params[:count].present? ? :loud : :plain, class: "x").inspect
    options = { at: 1 }
    options[:until] = 9 if params[:count].present?
    options[:at] = 2 if params[:page].present?
    @lines << options.map { |k, v| "#{k}=#{v}" }.join(",") << options.key?(:until).to_s << options[:at].to_s << Article.enum_words
  end
  def same_thing
    first, again = Article.order(:id).first, Article.order(:id).first
    other = params[:other].present? ? again : first
    none = params[:other].present? ? nil : first
    data = JSON.parse(%({"a": {"b": [1, 2]}, "c": {"b": [1, 2]}}))
    @lines << first.equal?(first).to_s << first.equal?(again).to_s << (first == again).to_s << first.equal?(other).to_s
    @lines << none.equal?(first).to_s << none.equal?(nil).to_s << nil.equal?(nil).to_s << first.equal?(nil).to_s
    @lines << data["a"].equal?(data["a"]).to_s << data["a"].equal?(data["c"]).to_s << (data["a"] == data["c"]).to_s << data["z"].equal?(data["a"]).to_s
    rows, twin = [ 1, params[:other].to_i ], [ 1, params[:other].to_i ]
    @lines << rows.equal?(rows).to_s << rows.equal?(twin).to_s << (rows == twin).to_s
  end
  def marked(kind, size: "small", **options)
    if kind == :loud
      options[:class] = [ "loud", size, options[:class] ].compact.join(" ")
      options.map { |k, v| "#{k}=#{v}" }
    else
      options[:class] = [ size, options[:class] ].compact.join(" ")
      options.to_a.flatten.map(&:to_s)
    end
  end

  # Rows put together, and what written SQL gives.
  NEWEST = Arel.sql("MAX(updated_at)")
  PLACES = { "short" => :about, "long" => :root }.freeze
  private def grouped
    by_user = Article.where(status: [ 0, 1, 2 ]).group(:user_id).count
    @lines << by_user.sort_by { |id, n| [ -n, id ] }.first(2).inspect << by_user[1].to_i.to_s << by_user[99].to_i.to_s
    @lines << Article.group(:status).order(status: :desc).count.map { |k, n| "#{k}=#{n}" }.join(",")
    @lines << Article.group(:user_id, :status).order(:user_id, :status).count.to_a.map(&:inspect).join(" ") << Article.group(:user_id, :status).count.fetch([ 1, "published" ], 0).to_s
    @lines << Article.where("views > ?", 0).group(:user_id).having("COUNT(*) >= ?", 1).order(Arel.sql("COUNT(*) DESC, articles.user_id")).pluck("articles.user_id", Arel.sql("COUNT(*)")).inspect
    @lines << Article.joins("JOIN articles other ON other.user_id = articles.user_id AND other.id > articles.id").group("articles.id", "other.id").order(Arel.sql("articles.id, other.id")).pluck("articles.id", "other.id", Arel.sql("COUNT(*)")).size.to_s
    @lines << Comment.group(:article_id).maximum(:id).sort.inspect << Article.group(:user_id).sum(:views).sort.inspect
    count, longest, at = Article.pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(views)"), NEWEST)
    @lines << "#{count} #{longest} #{at.present?}" << Article.where(id: 0).pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(views)")).inspect
    @lines << format("%d:%02d", *(count * 61).divmod(60)) << clocked(*[ 1, 2 ]) << "#{Article.first.cache_key_with_version.sub(/\d{8,}\z/, "at")} #{Article.first.cache_version.size} #{Article.first.cache_key}"
    last = [ "articles.status = ?", 1 ], [ "articles.user_id = ?", 1 ]
    @lines << Article.order(*last.map { |x| Arel.sql(Article.sanitize_sql_array(x)) }, id: :desc).ids.first(6).inspect
    ActiveRecord::Associations::Preloader.new(records: Article.limit(2).to_a, associations: :user).call
    runs = Article.order(:id).pluck(:status).chunk_while { |a, b| a == b }.map { |run| "#{run.first}x#{run.size}" }
    @lines << runs.join(" ") << [ "a", "b" ].each_index.map { |i| i * 2 }.inspect << 2.75.clamp(0.0, 1.5).to_s << 0.25.clamp(0.5..).to_s << Date.new(2026, 12, 30).jd.to_s
    found = Comment.order(:id).group_by(&:article_id).tap { |h| h.default = [] }
    @lines << found[1].size.to_s << found[987].size.to_s << found[987].map(&:author).inspect
    @lines << [ "short", "long", params[:to].to_s ].map { |to| place(to) }.inspect << place(params[:to].to_s, q: "1 2") << place("long", **extra(params[:to].to_s))
    told = Comment.joins(:article).order(:id).select("comments.*, articles.title AS article_title, articles.status AS article_status")
    @lines.concat(told.first(3).map { |c| "#{c.author} on #{c.article_title} #{c[:article_status].inspect}" })
    @lines << Digest(3, by: ", ", to: params[:to].to_s) << params.values_at(:to, :what).map { |x| x.to_s.presence }.inspect << (Article::KEPT * 2).to_i.to_s
    @lines << Article.order(:id).ids.first(4).sort_by.with_index { |id, i| [ id.odd? ? 0 : 1, -i ] }.inspect << %w[Article Comment].map(&:constantize).map(&:name).inspect
    first = Article.find_by(id: 1)
    @lines << first.model_name.element << send("#{first.model_name.singular}_path", first)
    @lines << Article.statuses[:published].to_s << Article.statuses["draft"].to_s << Article.where("status = ?", Article.statuses[:archived]).count.to_s
    paints = { "a" => 1, "b" => 2, "c" => 3 }.merge(params[:to].to_s => 4)
    @kept_paints = params[:to].present? ? paints.reject { |_, n| n == 2 } : {}
    @lines << paints.slice(*%w[c a zz].reject { |x| x == params[:to] }).map { |k, v| "#{k}#{v}" }.join << @kept_paints.stringify_keys.size.to_s
    loud = Article.joins(:comments).group("articles.id").order(Arel.sql("talk DESC, articles.id")).select("articles.*, COUNT(*) * 2 AS talk").where.not(status: :archived).having("COUNT(*) * 2 >= ?", 2).limit(4).to_a
    @lines << loud.map { |a| "#{a.id}#{a.status}" }.join(" ") << titled(loud.first) << titled("plain") << titled(nil).inspect
    row = [ 1, "two", nil ]
    @lines << [ row ].map { |*most, last| most << last.nil? }.inspect << [ 5, 9, 7, 1 ].max_by(2) { |x| x }.inspect << "a  bb   c".then { |x| x + params[:to].to_s }.squeeze(" ")
    @lines << (loud.any? && loud.first.comments.size.nonzero? && "talk").to_s << { "a" => 1, b: nil }.merge(params[:to].to_s => 2.5).size.to_s << { 1 => "x", 2 => nil }.merge(params[:to].to_s.size => "y").inspect
    many = params[:to].present? ? [ "x", nil ] : nil
    @lines << listed(*many, "end").inspect << listed("one", *Article.order(:id).ids.first(2)).inspect
    @lines << (Rails.application.message_verifier(:reports).verified(params[:to].to_s, purpose: :note) || "nobody signed this").to_s
    layout = Board.order(:id).first.layout.to_h
    @lines << layout.fetch("none", {}).to_h.transform_keys(&:to_sym).slice(:a, :b).size.to_s << layout.slice("size", "shape").size.to_s << Rails.cache.fetch("odd one") { { [ "a", nil ] => layout["size"] } }.size.to_s
    # A piece of the layout by a name that may not have been given.
    @lines << layout[params[:to].presence].nil?.to_s << layout[params[:to].presence].is_a?(Hash).to_s
    @lines << [ 3, 4 ].dup.insert(1, nil).inspect << (Article.order(:id).ids.first(2) + [ nil ]).inspect
  end
  def titled(thing) = thing.respond_to?(:title) ? thing.title : thing
  def listed(*things) = things.compact
  def Digest(...) = Shelf::Digest.call(...)
  def clocked(hours, minutes) = "#{hours}h#{minutes}"
  def place(to, **more) = public_send(:"#{PLACES.fetch(to, :articles)}_path", **more)
  def extra(to) = to.present? ? { to: to } : {}

  # The same moment in a zone of the reader's own, and what its days and clocks make of it.
  private def zone(name, at)
    zone = ActiveSupport::TimeZone[name] || ActiveSupport::TimeZone["UTC"]
    here = at.in_time_zone(zone)
    @lines << zone.name << zone.tzinfo.identifier << here.strftime("%a %-d %b %Y %H:%M:%S %Z %z %:z %s") << here.iso8601 << here.to_s << here.iso8601(3)
    @lines << here.to_date.iso8601 << here.beginning_of_day.iso8601 << here.end_of_day.iso8601(6) << here.utc_offset.to_s << here.zone
    @lines << (here + 1.day).iso8601 << (here - 2.weeks).iso8601 << (here + 1.month).iso8601 << (here + 90.minutes).iso8601 << here.change(hour: 2, min: 30).iso8601
    @lines << zone.local(here.year, here.month, here.day, 1, 30).iso8601 << zone.local(here.year, here.month, here.day, 2, 30).iso8601 << here.to_date.in_time_zone(zone).iso8601
    @lines << (here == at).to_s << (here > at - 1.second).to_s << here.all_day.cover?(at).to_s << here.utc.iso8601 << at.in_time_zone("Asia/Tokyo").hour.to_s
    @lines << Article.where(created_at: ..here).count.to_s
    # A format the reader asks for: one of those the club writes somewhere ("%-d %B %Y", "%A %e %b, %l:%M %p", '%Y-%j %^a').
    asked = params[:f].presence || "%H:%M"
    named = params[:k] == "long" ? :long : :short
    @lines << here.strftime(asked) << at.strftime(asked) << here.to_date.strftime(asked) << I18n.l(here, format: asked) << I18n.l(at, format: named) << I18n.l(here, format: named) << I18n.l(here) << I18n.l(here.to_date, format: named)
    @lines << ActiveSupport::Duration.build(params[:at].to_i).iso8601 << ActiveSupport::Duration.build(params[:at].to_i % 700_000 - 90_000).iso8601 << ActiveSupport::Duration.build(params[:at].to_i % 7).iso8601
    day = here.to_date
    @lines << day.beginning_of_month.to_s << day.end_of_month.to_s << day.beginning_of_week.to_s << day.end_of_week.to_s << day.beginning_of_year.to_s << day.next_month.to_s << day.prev_year.to_s << day.yday.to_s << day.cwday.to_s
    @lines << here.beginning_of_month.iso8601 << here.end_of_week.iso8601(6) << at.end_of_month.iso8601(6) << at.beginning_of_week.iso8601 << at.next_month.iso8601 << at.beginning_of_minute.iso8601 << here.end_of_year.iso8601
    @lines << (here - at).abs.to_s << (at - 90.seconds < at).to_s << ((at + 3.hours) - at).round.to_s
    @lines = @lines.map { |line| line.tr(":", ".") }
  end

  # A count of its own, past the checks and the time of change.
  def touch
    article = Article.find(params[:id])
    before = article.updated_at
    article.update_column(:views, (article.views || 0) + 1)
    article.update_columns(featured: true)
    # Reached after a write, and nothing the compiler takes: Rails has to start again, with the write undone.
    @odd = ObjectSpace.garbage_collect if params[:how] == "odd"
    raise ActiveRecord::RecordNotFound, "gone" if params[:how] == "gone"
    render plain: "#{article.views} #{article.featured} #{article.reload.updated_at == before}"
  end
end
