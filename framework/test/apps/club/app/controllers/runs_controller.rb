# Runs (app/models/runs.rb), said a line each, and fields whose names are worked out.
class RunsController < ApplicationController
  allow_unauthenticated_access

  # A span kept or not, a lambda handed on, a cookie that counts in one place only, and where the request came from.
  def booked
    @hours = params[:from].to_i..params[:till].to_i if params[:from].present?
    fee = params[:fee].to_i
    booking = Booking.new(Booking::Order.new(hall: "north", span: @hours, rate: -> { params[:fee].present? ? "#{fee * 2} for #{params[:who]}" : "free" }))
    other = Booking.new(Booking::Order.new(hall: "south", span: 9..12))
    cookies[:hall] = { value: "n h", path: "/runs", httponly: true, same_site: :lax } if params[:keep]
    cookies.delete(:hall, path: "/runs") if params[:drop]
    mark = SecureRandom.uuid
    named = params[:words].to_s.split(",").lazy.map(&:strip).find { _1.size > 3 }
    render plain: [ booking.told, other.told, booking.same?(other), mark.match?(/\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/), request.ssl?, named.inspect, cookies[:hall].inspect ].join("\n")
  end

  # A hash of the record's own written into by a method, and what a save changed.
  def kept
    board = Board.order(:id).to_a.find { _1.layout.present? }
    return render(plain: "no board") unless board
    was = board.name
    told = [ board.add_minutes(Date.new(2027, 1, 2), params[:before].to_i, params[:after].to_i), board.layout.to_json, board.saved_change_to_name.inspect ]
    board.update!(name: params[:name].presence || "again")
    told << board.saved_change_to_name.inspect << board.name_previous_change.inspect << board.saved_change_to_opened_on.inspect
    board.update_columns(name: was)
    told << Runs.places << Runs.counted("runs #{params[:after]}").inspect << Runs.counted("runs 2").inspect
    Tally.where(key: "runs").delete_all
    told << board.marked(1, 3, params[:steady].present?) << Board.numbers(params[:words].to_s.split(",")).inspect
    render plain: told.join("\n")
  end

  # A name that is given once or many times, and a mark read back inside the model.
  def picked
    ids = picked_ids(params[:ids])
    article = Article.order(:id).first
    found = Article.by_mark(article.signed_id(purpose: :run)) if article && params[:mark] == "made"
    kind = ids.public_send(params[:least] ? :min : :max)
    render plain: "#{ids.inspect} #{picked_ids(params[:others]).size} #{kind.inspect} #{found&.id.inspect}"
  end

  def show
    runs = Runs.new(params[:words].to_s.split(","))
    @key = params[:key]
    @lines = [ runs.placed, runs.turned, runs.groups.map { [ _1.name, _1.members ] }, runs.by_name, runs.sums, runs.flags(params[:n].to_i), runs.told.map { |k, h| [ k, h.to_a ] },
      runs.pushed(params[:more], params[:extra].to_s.split(",")), runs.runs, runs.ends, runs.found, runs.later, runs.based, runs.given_words, runs.unrolled ].map(&:inspect)
    @lines << runs.asked(@key).inspect if Runs::READERS.key?(@key)
    @lines << Runs.told_apart.map(&:inspect).join(" | ")
    @lines << Runs.changed_inside(params[:n].to_i).map(&:inspect).join(" | ")
    @lines << Runs.letters.inspect << params[:words].to_s.inspect
    @lines << Runs.told_of(params[:at].to_s.split(",", -1))
    first = Article.order(:id).first
    @lines << runs.newest([ first&.created_at, (first.updated_at if first && params[:n]) ]).positive?.to_s
    @loaded = [ first, Entry.order(:id).first ].compact.map { |r| [ r.association(:user).loaded?, r.user&.id, r.association(:user).loaded? ] }
    # Read, named by includes, or asked of nobody: whether Rails has it already.
    fresh = Article.order(:id).first
    @told = [ fresh&.association(:user)&.loaded?.inspect, (fresh && fresh.comments.loaded?).inspect,
      Article.includes(:user, :comments).order(:id).limit(2).map { |x| [ x.association(:user).loaded?, x.comments.loaded? ] }.inspect,
      Article.preload(:comments).order(:id).first&.association(:user)&.loaded?.inspect, Entry.order(:id).includes(:user).first&.association(:user)&.loaded?.inspect ]
    fresh.user = fresh.user if fresh && params[:n]
    @told << fresh&.association(:user)&.loaded?.inspect
    # Named under another's: told of what is read through it, and of nothing else.
    asked = ->(a) { [ a.association(:user).loaded?, a.comments.loaded? ] }
    @deep = [ User.includes(articles: :comments).order(:id).limit(3).flat_map { |u| u.articles.sort_by(&:id).map { |a| asked.(a) } }.inspect,
      User.order(:id).limit(3).flat_map { |u| u.articles.where.not(title: nil).sort_by(&:id).map { |a| asked.(a) } }.inspect,
      Comment.includes(article: [ :user, :comments ]).order(:id).limit(3).map { |c| asked.(c.article) }.inspect,
      Comment.order(:id).limit(3).map { |c| [ c.association(:article).loaded?, asked.(c.article), c.association(:article).loaded? ] }.inspect ]
    talked = Comment.order(:id).limit(2).to_a
    ActiveRecord::Associations::Preloader.new(records: talked, associations: { article: :user }).call
    @deep << talked.map { |c| [ c.association(:article).loaded?, asked.(c.article) ] }.inspect
    if fresh
      said = [ fresh.comments.loaded?, fresh.comments.where.not(body: nil).to_a.size, fresh.comments.loaded?, fresh.comments.map(&:id).size, fresh.comments.loaded? ]
      @deep << said.inspect << fresh.comments.map { |c| c.association(:article).loaded? }.inspect
    end
    both = [ first, Entry.order(:id).first ].compact
    ActiveRecord::Associations::Preloader.new(records: both, associations: :user).call
    @after = both.map { |r| [ r.association(:user).loaded?, r.user&.id ] }
    @stamp = first && [ first.updated_at.utc.to_fs(:number), first.updated_at.to_date.to_fs(:number), first.updated_at.in_time_zone("Cairo").to_fs(:number) ]
    @lists = (Article.order(:id).limit(2).map(&:title) + Article.order(:id).limit(1).map(&:title)).inspect
    @joined = ([ first ].compact + Article.order(:id).limit(2)).map(&:id).size
  end

  private
    def picked_ids(value) = Array.wrap(value).grep(String).map(&:to_i).select(&:positive?).uniq
end
