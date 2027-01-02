# Ways to a page: a route of the app's own making (direct), links whose host and port come from the request unless the
# app gives them, a layout for one action only, a path joined as Pathname joins it, and sizes in bytes.
class WaysController < ApplicationController
  allow_unauthenticated_access
  layout "application", only: :show

  def show
    @size = params[:mb].to_i.clamp(0, 9).megabytes
  end

  # The encoding Rack would answer in, of those this page knows.
  def encoding
    response.headers["X-Way"] = params[:way].presence
    render plain: Rack::Utils.select_best_encoding(%w[ gzip identity ], Rack::Utils.q_values(request.headers["Accept-Encoding"])).inspect
  end

  # A template with no handler of its own (raw.js): its text, where the request takes JavaScript.
  def raw
  end

  # What a cookie written is worth: the hash it was given (true), where a method gives it back (as Campfire's
  # restore_authentication does); and what cookies.delete gives back, the cookie that was there.
  def jar
    kept = remember_pass || false
    gone = cookies.delete(:other)
    render plain: "#{kept ? "kept" : "lost"} #{gone.inspect} #{cookies[:pass].present?} #{Current.visitor.inspect}"
  end

  # An article and its writer, as a store of the process's own may keep them (RecordSnap).
  def snap
    article, writer = RecordSnap.fetch([ "article", params[:id].to_i ]) do
      found = Article.find(params[:id])
      [ found, found.user ]
    end
    render plain: "#{article.title} by #{writer.email_address} #{article.created_at.to_i}"
  end

  def plain
    @size = params[:mb].to_i.megabytes
    render :show
  end

  # Boards with their notices loaded beforehand (has_rich_text's own scopes): the same page as without.
  def notices = render(:notices, layout: false)
  # A question the app adds to String, asked of a text from the request and of texts written out.
  def shouty = render(plain: [ params[:w].to_s.shouty?, %w[HELLO Hi].map { |w| w.shouty? } ].inspect)
  def notice_words = render(plain: Board.order(:id).map { [ _1.notice_words, _1.notice.body&.fragment&.find_all("li")&.any? ] }.inspect)

  # Strict loading: what is not loaded beforehand is an error in Rails (here said by the page); what only loads
  # beforehand, or not, changes nothing.
  def strict
    firsts = Article.order(:id).limit(2)
    names = case params[:how]
    when "rel" then firsts.strict_loading.map { _1.user&.email_address }
    when "own" then firsts.map { _1.strict_author&.email_address }
    when "loaded" then firsts.includes(:strict_author).map { _1.strict_author&.email_address }
    when "off" then firsts.strict_loading(false).map { _1.user&.email_address }
    when "skipped"
      q = firsts.includes(:user)
      kept = q.limit(1)
      q.skip_preloading!
      [q.map { _1.association(:user).loaded? }, kept.map { _1.association(:user).loaded? }, q.map { _1.user&.email_address }]
    else firsts.skip_preloading!.map(&:title)
    end
    render plain: names.inspect
  rescue ActiveRecord::StrictLoadingViolationError
    render plain: "strict"
  end

  # A page of articles, a list of the app's own (Article::Page < Array); the one put together from two is a page too.
  def page
    @page = Article::Page.load(Article.order(:id).includes(:user), (params[:n] || "3").to_i)
    return render(json: @page) if params[:json]
    @before = @page.map { _1.association(:user).loaded? }
    @joined = Article::Page.new(@page.first(1) + [Article.find(2)], Article.includes(:user))
    @plain = Article.order(:id).includes(:user).skip_preloading!.last(2)
    render :page, layout: false
  end

  # Collections kept each under what a block gives for it: all loaded beforehand first, then every key worked out.
  def kept
    @page = Article::Page.load(Article.order(:id).includes(:user), 2)
    @query = Article.order(:id).limit(3).includes(:user).skip_preloading!
    render :kept, layout: false
  end

  # The kind the request asks for first, as a text.
  def format_name = render(plain: "#{request.format.to_s} #{request.format.html?}")

  # A hash by identity: two records of the same row are two keys, and each is asked by the very record.
  def seen
    a = Article.find(1)
    b = Article.find(1)
    [ a, b, a ].each { |x| seen_number(x) }
    render plain: "#{@seen.size} #{seen_number(a)} #{seen_number(b)} #{@seen.key?(Article.find(1))} #{@seen.fetch(a)} #{@seen.compare_by_identity?} #{a == b}"
  end

  # What a page provides for its layout (provide, and Turbo's helpers that use it).
  def provided = render(:provided, layout: false)

  # The whole session as a hash, in the order Ruby has it, before and after the page puts things there.
  def sessioned
    before = session.to_hash.deep_dup
    session[:seen_at] = params[:n] if params[:n]
    session.delete(:seen_at) if params[:drop]
    session[:seen_at] = "again" if params[:again]
    after = session.to_hash
    id = after["session_id"].to_s
    render plain: [ ActiveSupport::JSON.encode(after.except("_csrf_token")).sub(id, "ID"), id.size, after == before, ActiveSupport::JSON.encode([ "key", after.except("_csrf_token") ]).bytesize, after.except("session_id", "_csrf_token").keys.join(",") ].join("\n")
  end

  # The whole cookie jar as a hash: as the request's header gave it, then what the page set and deleted, in order.
  def jarred
    cookies[:fresh] = "new one" if params[:set]
    cookies[:plain] = "changed" if params[:change]
    cookies.delete(:plain) if params[:drop]
    cookies[:plain] = "back" if params[:back]
    render plain: ActiveSupport::JSON.encode(cookies.to_h.except("_club_session", "session_id"))
  end

  # A page the process keeps, rendered once under a lock of its own.
  def desk
    key = "desk/#{params[:n].to_i}"
    body = DeskCache.instance.read(key)
    hit = !body.nil?
    body ||= DeskCache.instance.synchronize_render(key) { DeskCache.instance.read(key) || DeskCache.instance.write(key, "page #{params[:n].to_i}") }
    render plain: "#{body} #{hit} #{DeskCache.instance.size}"
  end

  # Times in formats of the app's own.
  def stamped
    a = Article.order(:id).first
    t = a.created_at
    render plain: [ t.to_fs(:club_stamp), t.to_formatted_s(:club_day), t.to_fs(:short), t.to_fs(:db), a.updated_at.to_fs(:club_stamp) ].join("\n")
  end

  # Links to lists: a word and a record, a record and a word, and nil left out.
  def linked
    @article = Article.order(:id).first
    @maybe = Article.find_by(id: params[:maybe])
    render :linked, layout: false
  end

  # Forms whose token the app's own token_tag says, through two helpers.
  def forms = render(:forms, layout: false)

  # Images with a size, and preload links past what one header holds.
  def imaged
    @pic = params[:pic].presence || "shelf.svg"
    render :imaged, layout: false
  end

  # Whether a query has records, where it is limited to none or to some past an offset.
  def any_at_all
    q = Article.order(:id)
    render plain: [ q.limit(0).any?, q.limit(0).exists?, q.limit(0).empty?, q.limit(0).none?, q.limit(0).present?, q.limit(0).blank?,
      q.limit(2).any?, q.offset(1_000_000).any?, q.limit(1).offset(1).exists?, q.limit(0).count ].inspect
  end

  # Whether each of a list of names is loaded, asked in turn: all?, any? and none? stop at the first that settles it.
  def all_loaded
    seen = []
    found = [ Article.order(:id).first, Article.includes(:user).order(:id).first, Article.includes(:user, :comments).order(:id).first ]
    told = found.map do |a|
      [ %i[user comments].all? { |n| a.association(n).loaded? }, %i[user comments].any? { |n| a.association(n).loaded? },
        %i[comments user].none? { |n| seen << n; a.association(n).loaded? } ]
    end
    render plain: [ told, seen ].inspect
  end

  # A query without some of its records (without, excluding).
  def others
    firsts = Article.order(:id).limit(5)
    one = Article.find(1)
    render plain: [ firsts.without(one).map(&:id), firsts.without(nil).map(&:id), firsts.excluding(Article.find(2), Article.find(3)).map(&:id),
      User.order(:id).without(one.user).map(&:id), firsts.without(Article.new).map(&:id), firsts.without(one).without(one).count ].map(&:inspect).join("\n")
  end

  # The signed global id a record that can stand in rich text gives.
  def attached
    pin = Round.order(:id).first
    render plain: [ pin&.attachable_sgid, pin&.attachable_sgid == pin&.to_sgid(expires_in: nil, for: "attachable")&.to_s ].inspect
  end

  # Addresses from a direct route whose block takes a record before its options.
  def marked
    a = Article.order(:id).first
    b = Article.find(2)
    render plain: [ article_mark_path(a), article_mark_url(a), article_mark_path(b, anchor: "top"), article_mark_url(b, q: params[:q]),
      member_marks_path, member_marks_path(member_id: 7), member_marks_url(q: 1) ].join("\n")
  end

  # What each of a record's errors says, gone through with map.
  ERROR_WORDS = { title: { taken: :title_taken, blank: :title_missing }, base: { invalid: :whole } }.freeze
  def failing
    a = Article.new(title: params[:t].to_s, body: "short")
    a.valid? if params[:check]
    a.errors.add(:title, :taken) if params[:taken]
    a.errors.add(:base, :invalid) if params[:whole]
    a.errors.add(:title, "a word of its own") if params[:text]
    render plain: [ a.errors.map { |e| [ e.attribute, e.type ] }, a.errors.map { |e| ERROR_WORDS.dig(e.attribute, e.type) }.uniq, a.errors.map(&:message) ].map(&:inspect).join("\n")
  end

  # A list of the app's own filled one by one, and one of another kind made from it.
  def stacked
    s = Article::Stack.new
    Article.order(:id).limit((params[:n] || "3").to_i).each { |a| s << a }
    top = s.top
    "before 7" =~ /(\d+)/
    found = params[:q] =~ /(\d+)/
    render plain: [ s.size, s.titles.inspect, top.size, top.first_title.inspect, Article::Stack.new.size, s.empty?, top.last&.id, found.inspect, $1.inspect ].join("\n")
  end

  # A collection that is a list or a query, whichever the page is asked for.
  def either = render(:either, layout: false)

  # What h (html_escape) gives for each kind of thing.
  def escaped = render(:escaped, layout: false)

  # Sizes in bytes as people read them, in the page's language.
  def sized
    @sent = params[:b].presence&.to_i
    @said = ActiveSupport::NumberHelper.number_to_human_size(2_500_000)
    render :sized, layout: false
  end

  # A page kept only where no nonce is made for it (a cache of whole pages, say): the settings asked at the start.
  def nonce
    cfg = Rails.application.config
    kept = request.get? && !cfg.content_security_policy_nonce_generator && !params[:n]
    render plain: "#{kept ? "kept" : "made"} #{cfg.content_security_policy_report_only.inspect}"
  end

  def seen_number(x)
    @seen ||= {}.compare_by_identity
    @seen[x] ||= @seen.size + 1
  end

  def remember_pass = cookies.signed.permanent[:pass] = { value: "p#{params[:n]}", httponly: true, same_site: :lax }

  def default_url_options
    { host: params[:host].presence, port: params[:port].presence, protocol: nil }.compact_blank
  end
end
