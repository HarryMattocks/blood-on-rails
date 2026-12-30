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
    when "away" then redirect_to articles_path and return
    when "bare" then render plain: "bare" and return
    when "json" then render json: { bare: true } and return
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
