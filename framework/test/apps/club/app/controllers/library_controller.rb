# The library desk: one address for each thing plain Ruby is asked to do.
class LibraryController < ApplicationController
  allow_unauthenticated_access
  around_action :at_the_desk
  around_action :stamped, if: :stamp_asked?
  # What the process keeps for itself: words shouted once, and how often each reader has knocked on the quiet door.
  SHOUTED = Concurrent::Map.new
  KNOCKS = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)
  GUARD = Mutex.new
  SHELF_HEADERS = %w[content-type x-shelf-row x-not-there].freeze
  rate_limit to: 3, within: 1.minute, by: -> { params[:who].presence || 7 }, store: KNOCKS, only: :quiet_door, with: -> { render plain: "Too many knocks", status: :too_many_requests }
  layout "library"
  # Counted in the cache, by the address the request came from; past the limit the answer is the controller's own.
  # Counted in the process's own memory, with a "no" that compiled code cannot write whole (one branch of it is
  # Rails'), or that is Rails' own: such a door is Rails' altogether, since Rails would not know the count.
  rate_limit to: 2, within: 1.minute, store: KNOCKS, name: "side", only: :side_door, with: -> {
    if params[:loud]
      w = params[:wide] ? (Time.current - 1.day)..Time.current : Time.current.all_day
      render plain: "Too loud, #{Seat.where(created_at: w).count}", status: :too_many_requests
    else
      render plain: "Too many at the side", status: :too_many_requests
    end
  }
  rate_limit to: 2, within: 1.minute, store: KNOCKS, name: "back", only: :back_door
  rate_limit to: 3, within: 1.minute, only: :knock, with: -> { render plain: "Too many knocks from #{request.remote_ip}", status: :too_many_requests }

  def show
    @lines = []
    case params[:what].to_s
    when "book"
      book = Shelf.find(params[:slug])
      @lines << book.to_s << "long: #{book.long?}" << book.tags.join("/")
    when "list" then Shelf.sorted(params[:by].to_s).each_with_index { |b, i| @lines << "#{i + 1}. #{b}" }
    when "tag"
      found = Shelf.tagged(params[:tag].to_s)
      @lines << "#{found.size} found"
      @lines.concat(found.map(&:title))
    when "loan" then loan
    when "shelves" then Shelf.shelves.each { |k, slugs| @lines << "#{k}: #{slugs.join(", ")}" }
    when "long" then Shelf.each_long { |b| @lines << b.slug }
    when "hours" then @lines << Shelf.hours << "#{Shelf::COUNT.call(Shelf::ALL)} books"
    when "words" then words(params[:text].to_s)
    when "site"
      uri = URI.parse(params[:url].to_s)
      @lines << (uri.is_a?(URI::HTTP) ? "the web" : "elsewhere") << "host #{uri.host}" << "path #{uri.path}" << "query #{uri.query}" << uri.to_s
    when "ago"
      from, to = params[:from].to_i, params[:to].to_i
      @lines << helpers.distance_of_time_in_words(from, to) << helpers.distance_of_time_in_words(from, to, include_seconds: true) << helpers.distance_of_time_in_words(Shelf::OPENED + from, Shelf::MOVED)
      @lines << "opened #{helpers.time_ago_in_words(Shelf::OPENED)} ago"
    when "kept" then kept(params[:of].to_s, params[:key].to_s)
    when "seen" then seen(params[:tags].to_s.split(","))
    when "pill" then return render(html: helpers.dotted(helpers.pill(params[:text].to_s, strong: params[:strong].present?), helpers.number_with_delimiter(Shelf::ALL.sum(&:pages)), "<raw>"))
    when "bare" then return render(html: "<i>#{params[:text]}</i> & co", status: :accepted)
    else raise Shelf::Missing, "no such desk"
    end
    render plain: @lines.join("\n")
  rescue Shelf::Missing => e
    render plain: "missing: #{e.message}", status: :not_found
  rescue URI::InvalidURIError
    render plain: "not an address", status: :unprocessable_entity
  end

  # A page that reads a helper's constant and the library's objects.
  def colours
  end

  # A page that asks Action View for more than tags (app/helpers/library_helper.rb).
  def desk
  end

  # A page that knows its own address, with texts whose values depend on which text it is (GuideHelper).
  def guide
  end

  def topic = render(:guide)

  # The club's circles, found by a pattern each holds, by the years each ran, and by what its rules say of it.
  def circles
    found = Circles.find(params[:q])
    year = params[:y].presence&.to_i || 2022
    lines = [
      "found: #{found&.name} | #{found&.town} | #{found&.slug} | #{found&.tint}",
      "by slug: #{Circles.find_by_slug(params[:slug])&.to_s}",
      "in #{year}: #{Circles.in_year(year, params[:day].presence).map(&:name).join(", ")}",
      "not in #{year}: #{Circles.not_in(year).map(&:to_s).join(", ")}",
      "any #{Circles.any_in?(year)}, all #{Circles.all_in?(year)}, none like #{Circles.none_like?(params[:q])}, count #{Circles.count_like(params[:q])}",
      "notes: #{found ? Circles.notes(found).join(", ") : "-"}",
      "once each: #{(Circles.in_year(year) + Circles::ALL.select { params[:q].to_s.match?(_1.nickname) }).uniq.map(&:name).join(", ")}",
      "first: #{found == Circles::ALL.first}, among this year's: #{found ? Circles.in_year(year).include?(found) : "-"}",
      "days: #{found ? [ found.days.none?(:mon), found.days.any?(params[:day].to_s.to_sym), found.days.all?(:fri), found.days.one?(:sat), found.name.chars.first(3).none?(params[:q].to_s.first.to_s) ].join(" ") : "-"}"
    ]
    lines << "nth: #{[ year, year - 2010, params[:q].to_s.size, -year, 111, 112, 23 ].map { "#{_1.ordinalize} #{_1.ordinal}" }.join(", ")}"
    note = Circles::Note.new(word: params[:q].to_s, weight: year - 2020).to_h
    lines << "note: #{note[:word]} #{note[:weight]} #{note[:heavy]} #{note.keys.join(",")}"
    lines << "more than one: #{params[:q].to_s.pluralize} / #{params[:day].to_s.singularize} / #{"person".pluralize}"
    sent = JSON.parse(params[:j].presence || %({"a":"x,y","b":["p","q,"],"c":"plain"}))
    lines << "sent: #{%w[a b c].map { |k| "#{k}=#{sent[k].include?(",")}/#{sent[k].include?("p")}" }.join(" ")}"
    odd = params[:odd] == "list" ? [ year ] : params[:odd] == "text" ? year.to_s : params[:odd] == "none" ? nil : year
    lines << "in a year that may be anything: #{Circles.in_year(odd).map(&:name).join(", ")} / #{(2019..2021).cover?(odd)} / #{(..2020).include?(params[:y]&.to_i)}"
    lines << "listens to: #{Turbo::StreamsChannel.signed_stream_name([ "circles", params[:day].to_s, year ])} #{found ? Turbo::StreamsChannel.signed_stream_name(found.slug) : "-"}"
    fruit = %w[pear apple plum fig] + [ params[:q].to_s ]
    lines << "in order: #{fruit.sort_by.with_index { |w, i| [ w.size, -i ] }.join(",")} / #{fruit.select.with_index { |_w, i| i.even? }.join(",")} / #{fruit.reject.with_index { |w, i| w.size > i + 2 }.join(",")} / #{fruit.max_by.with_index { |w, i| w.size * 10 + i }}"
    key = Circles.key_of(params[:kind].to_s, params[:town].to_s)
    lines << "by key: #{key ? Circles::ALL.select { _1.is_a?(key.first) && _1.town.downcase.include?(key.last.to_s.downcase) }.map(&:name).join(",") : "no key"}"
    lines << "by kind: #{found ? Circles.of_kind?(found, params[:kind].to_s) : "-"} / #{found ? Circles.kind_param(found, found.town.downcase) : "-"} / #{Circles::KINDS.keys.join(",")} #{Circles::KINDS.key?(params[:kind].to_s)} #{Circles::KINDS["note"] == Circles::Note}"
    rules = Circles::Rules
    lines << "by a name: #{rules::ALL.size} rules, #{rules::Bright.call(Circles::ALL.first).join}, #{rules::MOST}"
    render plain: lines.join("\n")
  end

  # A margin of the page, made once by a block of the page and kept as markup (Margin).
  def margin
  end

  # A count and a once-only mark in a store of the process: Rails would not see them, so these are Rails' to answer.
  def tally = render(plain: "tally #{KNOCKS.increment("tally", 1, expires_in: 1.minute)}")
  def once = render(plain: KNOCKS.write("once", true, unless_exist: true) ? "first" : "again")
  # A hash read from JSON, merged with one written here whose keys are made texts: a text and a list of texts under them.
  def json_merged
    was = JSON.parse('{"a":1,"source":"old","kept":[true,null]}')
    details = { source: "blocked_terms", terms: params[:w].to_s.split(","), n: params[:w].to_s.size }
    render plain: JSON.generate(was.merge(details.stringify_keys))
  end
  def side_door = render(plain: "in by the side")
  def back_door = render(plain: "in by the back")
  def knock = render(plain: "Come in, #{request.remote_ip}")

  # A second limit, by the client's network rather than its address: an IPv6 line counts as its /64.
  rate_limit to: 2, within: 1.minute, only: :ring, by: -> { LibraryController.network(request.remote_ip) }, name: "ring",
             with: -> { render plain: "Too many rings from #{LibraryController.network(request.remote_ip)}", status: :too_many_requests }
  def self.network(address)
    ip = IPAddr.new(address.to_s)
    ip.ipv6? && !ip.ipv4_mapped? ? "#{ip.mask(64)}/64" : ip.native.to_s
  rescue IPAddr::Error
    address.to_s
  end
  # Turbo's streams, for a request that asks for them: a text, a partial, a record, several at once.
  def streams
    first = Article.order(:id).first
    respond_to do |format|
      format.html { render plain: "a page: #{request.format.html?} #{request.format.turbo_stream?}" }
      format.json { redirect_to "/library/guide" }
      format.csv { head :accepted }
      format.text { render json: { n: params[:n] } }
      format.xml { render turbo_stream: turbo_stream.remove("x") }
      format.turbo_stream do
        list = [ turbo_stream.update("count", params[:n].to_s), turbo_stream.remove(first), turbo_stream.remove_all(".gone li") ]
        list << turbo_stream.append_all(".shelf li", "<b>#{ERB::Util.html_escape(params[:n])}</b>") if params[:n].present?
        render turbo_stream: [ turbo_stream.replace("panel", partial: "library/panel", locals: { title: "Streamed <#{params[:n]}>", foot: params[:n] }), *list,
          turbo_stream.prepend(first, "kept & <i>raw</i>", method: params[:how]), turbo_stream.before("a\"b", html: "x < #{params[:n]}"), turbo_stream.after(:list) ], status: params[:n] == "0" ? 422 : 200
      end
    end
  end
  def stream = render(turbo_stream: turbo_stream.replace_all(Article.order(:id).first, partial: "library/panel", locals: { title: params[:n].to_s }))
  def streamed = (@n = params[:n].to_i)

  # A check asked for by name, a method that goes on to the one above it, and a partial as a text.
  skip_forgery_protection only: :checked
  def checked
    verify_authenticity_token if params[:strict].present?
    html = render_to_string(partial: "library/panel", locals: { title: "Checked <#{params[:n]}>" }, formats: :html)
    render plain: "checked by #{house(params[:n].to_s)}: #{html.size} #{html}"
  end

  # The shelf as a file to keep: by its kind, by its name, shown in the page or handed over.
  def export
    rows = Shelf::ALL.map { |b| "#{b.slug},#{b.pages}" }.join("\n")
    case params[:as]
    when "csv" then send_data rows, type: :csv, filename: "#{params[:name].presence || "shelf"}.csv"
    when "cal" then send_data "BEGIN:VCALENDAR\r\n#{rows}\r\nEND:VCALENDAR", type: "text/calendar; charset=utf-8", disposition: "inline", filename: "shelf.ics"
    when "json" then send_data({ books: Shelf::ALL.size }.to_json, type: :json, disposition: :attachment, status: 203)
    when "xml" then send_data("<shelf/>", type: "application/xml", disposition: :inline)
    else send_data rows
    end
  end

  # Marks in the request: one this page leaves for the shelf on the way out, one the edge's lock left for the page.
  def marks
    request.env["club.known_reader"] = true if params[:known].present?
    response.headers["X-Shelf-Offer"] = "yes"
    taken = request.env.delete("club.from_edge")
    render plain: "from the edge: #{request.env["club.from_edge"] == true}, marked: #{request.env.key?("club.from_edge")}, visitor: #{request.env["club.visitor"]}, nobody's: #{request.env["club.nobody"].nil?}, taken: #{taken == true} #{request.env.key?("club.from_edge")}"
  end

  # What the process remembers between requests, in a store of its own beside Rails.cache.
  def recalled
    count = Recall.fetch("articles", warm: true) { Article.count }
    first = Recall.fetch([ "first", params[:n].to_s ], ttl: 1.minute) { Article.order(:id).first&.title.to_s }
    latest = Recall.records("latest", Article) { Article.order(id: :desc).limit(2).to_a }
    one = Recall.record("one", Article, warm: true) { Article.order(:id).first }
    Recall.forget("articles") if params[:forget].present?
    render plain: "#{count} articles, the first #{first}; a store of nothing: #{Recall.store.is_a?(ActiveSupport::Cache::NullStore)} #{Rails.cache.is_a?(ActiveSupport::Cache::NullStore)}; warm: #{Recall.keep_warm}; latest #{latest.map(&:title).join(" + ")}, #{latest.first&.persisted?} #{latest.first&.changed?}; one #{one&.title}"
  end

  def quiet_door = render(plain: "in, #{SHOUTED.compute_if_absent([ "shout", params[:who].to_s ]) { params[:who].to_s.upcase }} #{SHOUTED.key?("nobody")}")

  # A page that takes If-None-Match out of its request is never "not modified"; one that puts it back may be.
  def unread
    was = request.env.delete("HTTP_IF_NONE_MATCH") if params[:take].present?
    request.env["HTTP_IF_NONE_MATCH"] = was if params[:back].present?
    said = GUARD.synchronize { SHOUTED.compute_if_absent("said") { "once" } }
    return render(plain: "quiet") if params[:quiet].present?
    render plain: "taken #{was || "nothing"}, now #{request.headers["If-None-Match"] || "nothing"}, said #{said}, crumb #{LibraryController.crumb_in(cookies)}"
  end

  def self.crumb_in(jar, fallback: "none") = jar[:crumb].presence || fallback

  # A section of the library named in the address: its own loader, when there is one, by a name that is worked out.
  SECTIONS = %w[new old lent-out reading-room].freeze
  def section
    @section = params[:section].presence_in(SECTIONS) || "new"
    send(:"load_#{@section.underscore}") if respond_to?(:"load_#{@section.underscore}", true)
    plain = I18n.transliterate(params[:word].presence || "plain words") + " / " + I18n.transliterate(params[:word].to_s, locale: :en)
    count = Article.uncached { Article.count }
    from = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h
    render plain: "#{@section}: #{@loaded || "nothing loaded"}; #{plain}; #{count} articles; asked #{from[:section] || "nothing"}; a ledger page: #{ledger_page?(params[:to].to_s)}; goes to #{route_of(params[:to])}"
  end

  # A page that asks the shelf to keep it: the shelf's keeping is Rails' to do for now.
  def shelved
    # A page the shelf has, and that is still fresh, is given as it was kept, with the headers kept with it.
    at_hand = PageShelf.at_hand([ "library/shelved", params[:n].to_i ]) if params[:keep].present?
    if params[:keep].present? && (page = at_hand || Rails.cache.read([ "library/shelved", params[:n].to_i ])) && page[:fresh_until].to_f > Time.now.to_f
      page[:headers].each { |name, value| response.headers[name] = value }
      response.headers["X-Shelf"] = at_hand ? "at hand" : "hit"
      response.headers["ETag"] = page[:etag] if page[:etag]
      return head(:not_modified) if page[:etag] && request.fresh?(response)
      return render(html: page[:body].html_safe, content_type: page[:headers]["content-type"])
    end
    if params[:keep].present?
      response.headers["X-Shelf-Row"] = "row #{params[:n].to_i}"
      request.env["club.page_shelf"] = { key: [ "library/shelved", params[:n].to_i ], fresh: 60.0, stale: params[:n].to_i * 2, headers: SHELF_HEADERS, made_at: Time.now.to_f }
    end
    # The shelf says whether the reader has the page already, so the mark is put aside for it.
    if params[:keep].present? && (mark = request.env.delete("HTTP_IF_NONE_MATCH"))
      request.env["club.page_shelf.aside"] = mark
    end
    request.env["club.page_shelf.held"] = "library/held/#{params[:n].to_i}" if params[:hold].present?
    render html: "<p>Shelved #{params[:n].to_i}</p>".html_safe
  end

  # Articles by how much one reader said of them: a join put together with Arel, the same for every request.
  SAID = "COUNT(*) AS n"
  def ranked
    said = Comment.where(author: "Reader 0").group(:article_id).select(:article_id, Arel.sql(SAID)).arel.as("said")
    articles = Article.arel_table
    list = Article.joins(articles.join(said, Arel::Nodes::OuterJoin).on(said[:article_id].eq(articles[:id])).join_sources)
      .order(Arel.sql("COALESCE(said.n, 0) DESC, articles.id DESC")).limit(params[:n].presence&.to_i || 5)
    list = list.where(user_id: params[:user]) if params[:user].present?
    # Comments by the article they are on: each list begins empty and is filled as they come.
    by = Comment.order(:id).limit(8).each_with_object({}) { |c, found| (found[c.article_id] ||= []) << c }
    words = %w[pear apple plum avocado peach].each_with_object({}) { |w, found| (found[w[0]] ||= []) << w.upcase }
    render plain: list.map { "#{_1.id} #{_1.title}" }.join("\n") + "\n#{list.size} in all\n" +
                  by.map { |id, cs| "#{id}: #{cs.map(&:id).join(",")}" }.join("; ") + "\n" + words.map { |l, ws| "#{l}=#{ws.join("+")}" }.join(" ") +
                  "\n" + Rails.cache.fetch([ "ranked-parts", words.keys, [], list.size, params[:user].present? ], expires_in: 60) { "kept #{list.size}" }
  end

  # The lists a pin keeps in its row (PostgreSQL), plucked beside its name.
  def pinned_lists
    rows = Pin.order(:id).limit(params[:n].presence&.to_i || 5).pluck(:id, :name, :numbers, :words)
    render plain: rows.map { |id, name, numbers, words| "#{name}: #{numbers.sum} of #{numbers.size} [#{words.join("|")}]" }.join("\n") +
                  "\n#{Pin.pluck(:numbers).sum(&:size)} numbers in all"
  end

  # Three stores in memory, each the process's own: what is made once is kept for the next request.
  def nooks
    key = params[:key].to_s
    nook = cranny = ledge = "kept"
    a = Nooks::Nook.fetch("nook/#{key}") { nook = "made"; "N#{key}" }
    b = Nooks::Cranny.fetch("cranny/#{key}") { cranny = "made"; key.upcase }
    c = Nooks::Ledge.fetch("ledge/#{key}") { ledge = "made"; key.size }
    render plain: "#{a} #{nook}, #{b} #{cranny}, #{c} #{ledge}, before: #{Nooks::Nook.kept?("nook/#{params[:other]}")}"
  end

  PINS = { "imports" => { "app" => "/a.js", "lib/one" => "/1.js", "lib/two" => "/2.js", "née" => "/n \"q\".js", "last" => nil }, "scopes" => {}, "n" => 3 }.to_json.freeze
  # A JSON document read, some of its pairs left out, and written again.
  def pins
    parsed = JSON.parse(PINS)
    kept = (parsed["imports"] || {}).reject { |name, _| name.start_with?(params[:without].presence || "-") }
    render plain: JSON.generate(parsed.merge("imports" => kept))
  end

  # The session begun again: what it held is gone, and what the flash was told before goes with it; what is put
  # there or said afterwards is in the new one.
  def afresh
    session[:word] = params[:word] if params[:word]
    flash[:notice] = "said before" if params[:early]
    reset_session if params[:again]
    session[:late] = params[:late] if params[:late]
    flash[:alert] = "said after #{params[:again]}" if params[:after]
    redirect_to "/library/said"
  end

  # Back where the request came from, with a word said as a notice or as an alert.
  def way_back
    ok = params[:ok].present?
    redirect_back fallback_location: "/library/said", (ok ? :notice : :alert) => "went back #{params[:ok]}"
  end

  # A name given a value only now and then, in what is gone through again and again: each time round it starts with
  # nothing, whatever it held the time before.
  def each_time
    out = []
    %w[a b c a].each do |w|
      mark = "!" if w == params[:w].to_s
      out << "#{w}#{mark}"
    end
    render plain: "#{out.join(" ")} | #{%w[up down up].map { |d| pressed_word(d, params[:w].to_s) }.join(" ")}"
  end

  # A list in the session that grows by what is asked for, each thing once.
  def word_list
    session[:words] = Array(session[:words]) | [ params[:w].to_s ] if params[:w]
    render plain: "#{Array(session[:words]).size}: #{Array(session[:words]).join(",")}"
  end

  # Said for this request only, said for the next one, and read back in the request that said it.
  def told
    ok = params[:ok].present?
    flash[:notice] = "for the next" if params[:next]
    flash.now[ok ? :notice : :alert] = "for now #{params[:ok]}" if params[:now]
    flash.now[:word] = params[:word] if params[:word]
    flash[:word] = "kept after all" if params[:keep]
    flash[:last] = "last of all" if params[:last]
    all = []
    flash.each { |name, text| all << "#{name}=#{text}" }
    render plain: "#{flash[:notice].inspect} #{flash[:alert].inspect} #{flash[:word].inspect} #{flash.empty?} | #{all.join(", ")}"
  end

  def said = render(plain: "#{session[:word].inspect} #{session[:late].inspect} #{flash[:notice].inspect} #{flash[:alert].inspect} #{flash[:word].inspect}")

  # A change that is taken back as if it had never been made, and whether two names stand for one record object.
  def unchanged
    a = Article.order(:id).first
    b = Article.order(:id).first
    a.views = a.views.to_i + params[:n].to_i + 1
    before = "#{a.changed?} #{a.views_was.inspect}"
    a.clear_attribute_changes([ :views ])
    a.title = "#{a.title}!" if params[:n].to_i > 1
    n = params[:n]&.to_i
    same = [ a.object_id == b.object_id, a.object_id == itself_of(a).object_id, a.object_id != b.object_id, a.object_id != n.object_id, n.object_id == params[:n]&.to_i.object_id, n.object_id == 5.object_id ]
    render plain: "#{before}; #{a.changed?} #{a.views_changed?} #{a.views_was.inspect} #{a.views} #{a.title_changed?}; #{same.join(" ")}; #{Array.wrap(params[:n]).grep(String).map(&:to_i).select(&:positive?).uniq.join(",")}."
  end

  THINGS = %w[Article Comment User].freeze
  # A thing of one of several kinds, found under a name the request gives: only the names the club lists.
  def thing
    kind = params[:kind].to_s
    raise ActiveRecord::RecordNotFound unless THINGS.include?(kind)
    thing = (kind == "Article" ? Article.where(featured: [ true, false ]) : kind.constantize).find(params[:id])
    render plain: "#{thing.class.name} #{thing.id} #{kind.constantize.count > 0}"
  end

  # A word spelled out is kept for the next time, and how many are kept is said.
  def spelled = render(plain: "#{Nooks::Spelled.out(params[:w].to_s, by: helpers)} #{Nooks::Spelled.out(params[:w].to_s, 3, by: helpers)} #{Nooks::Spelled.kept}")

  # What a store gives back is of the kind that was put there: a set beside the word for nothing, a list of ids
  # joined to another, a hash cut down to the ids asked for, of which some are nil, a set asked what is in it.
  def hatch
    n = params[:n].to_i
    ids = Nooks::Hatch.take("ids/#{n}") { Article.order(:id).limit(n).pluck(:id) }
    seen = Nooks::Hatch.take("seen/#{n}/#{params[:t]}") { n.zero? ? nil : Article.order(:id).limit(n).pluck(:id).to_set }
    sums = Nooks::Hatch.take("sums/#{n}") { Article.order(:id).limit(n).pluck(:id, :views).to_h { |id, views| [ id, views.to_i * 2 ] } }
    asked = Article.order(:id).limit(4).map { |a| a.featured ? nil : a.id }
    all = (Article.order(id: :desc).limit(2).map(&:id) + ids).uniq
    cut = sums.slice(*asked)
    mixed = sums.slice(*all)
    held = Nooks::Hatch.take("held/#{n}") { Article.order(:id).limit(n).pluck(:id).to_set }
    words = Nooks::Hatch.take("words/#{n}") { Article.order(:id).limit(n).pluck(:id).map { |id| "Article:#{id}" }.to_set }
    first = Article.order(:id).first
    picked = "one #{sums[first.id].inspect} #{sums[asked.first].inspect} #{sums[asked.last].inspect} #{sums.key?(n)} #{sums.key?(first.id + 1)}"
    sets = "held #{held.size} #{held.include?(2)} #{held.include?(5)}; words #{words.include?("Article:#{params[:w].to_i}")}"
    render plain: "#{sets}; #{picked}; all #{all.join(",")}; seen #{seen.nil? ? "nothing" : "some"}; cut #{cut.size}: #{cut.map { |id, sum| "#{id}=#{sum}" }.join(" ")}; mixed #{mixed.size}"
  end

  # Entries kept as their columns beside their notes', and made records again: each is given its note by hand.
  def kept_rows
    rows = Nooks::Ledge.fetch("rows/#{params[:n].to_i}") do
      Entry.order(:id).limit(params[:n].presence&.to_i || 3).includes(:note).map { |e| [ e.attributes_before_type_cast, e.note&.attributes_before_type_cast ] }
    end
    entries = rows.map do |e_attrs, n_attrs|
      Entry.instantiate(e_attrs).tap do |entry|
        entry.association(:note).tap { |assoc| assoc.target = n_attrs && Note.instantiate(n_attrs) }.loaded!
      end
    end
    render plain: entries.map { |e| "#{e.id} #{e.title}: #{e.note&.body || "no note"}" }.join("\n") + "\n#{entries.size} entries"
  end

  # Slips, each given what a helper says of it: a hash of one shape or another.
  def slips
  end

  # What the database picks for each comment: one column or another, as a CASE written in SQL says.
  PICKED = "CASE WHEN comments.article_id > 1 THEN comments.article_id ELSE comments.id END"
  def picked
    rows = Comment.order(:id).limit(params[:n].presence&.to_i || 6)
      .pluck(:id, Arel.sql(PICKED), Arel.sql("CASE WHEN comments.article_id = 1 THEN comments.author END"),
             Arel.sql("CASE WHEN comments.id > 2 THEN comments.body WHEN comments.id = 1 THEN comments.author ELSE NULL END"))
    sums = Comment.pluck(Arel.sql(PICKED)).sum
    # Articles someone wrote under, whoever it is: the name goes into the SQL of the inner query, question mark and all.
    by = Article.where(Comment.where(author: params[:who].to_s).where("comments.article_id = articles.id").arel.exists).order(:id).pluck(:id)
    render plain: rows.map { |id, n, who, said| "#{id}: #{n + 1} #{who || "-"} [#{said&.first(12) || "nil"}]" }.join("\n") + "\nin all #{sums}\nby #{params[:who]}: #{by.join(",")}"
  end

  # The stamps of the first articles, each a digest of the moments it hangs on.
  def stamps
    articles = Article.order(:id).limit(params[:n].presence&.to_i || 3).to_a
    stamps = Stamps.new(articles)
    render plain: articles.map { |a| "#{a.id}: #{stamps.for(a, params[:c].to_i) if params[:mark].present?}#{stamps.spelt(a, params[:c].to_i) if params[:spelt].present?} #{stamps.said(a)}" }.join("\n") + "\ncomments: #{stamps.any?("c")}, pictures: #{stamps.any?("z")}"
  end

  # Lines kept as a list of hashes and read back one by one; and picks kept as a hash, asked of the database again.
  def lines
    key = "library/lines/#{params[:n].to_i}"
    Rails.cache.write(key, [ { key: "one", text: "First & foremost", weight: 3 }, { "key" => "two", "text" => "Second", "weight" => nil } ], expires_in: 60) if params[:make].present?
    read = Array(Rails.cache.read(key)).map { |line| line.symbolize_keys }.map { |line| "#{line[:key]}: #{line[:text]} (#{line[:weight] || "light"})" }
    picks = Rails.cache.fetch("library/picks/#{params[:n].to_i}", expires_in: 60) do
      { word: params[:word].presence, ids: Article.order(:id).limit(params[:n].to_i).ids, pairs: (Article.order(:id).limit(2).map { [ _1.id.to_s, _1.title ].compact } if params[:word].blank?) }
    end
    found = Article.where(id: picks[:ids]).order(:id).index_by(&:id)
    render plain: "#{read.size} lines: #{read.join("; ")}\npicked #{picks[:ids].filter_map { found[_1]&.title }.join(", ")} for #{picks[:word] || "nobody"}"
  end

  # What the shelf keeps for a number.
  def shelf
    page = Rails.cache.read([ "library/shelved", params[:n].to_i ])
    return render(plain: "nothing on the shelf") unless page
    by_words = page.symbolize_keys
    return render(plain: "by words: #{by_words[:etag]}, #{by_words["etag"].nil?}, #{by_words.key?(:body)}, #{by_words.key?(:nothing)}, #{Digest::MD5.hexdigest(by_words[:etag])}") if params[:words].present?
    render plain: "#{page[:body].bytesize} bytes, #{page[:etag]}, with #{page[:headers].map { |name, value| "#{name}=#{value}" }.join("; ")}, " \
                  "fresh for #{(page[:fresh_until].to_f - page[:made_at].to_f).round}s and stale #{(page[:stale_until].to_f - page[:fresh_until].to_f).round}s more"
  end

  # A comment's piece as the database has it, or as the page gave it.
  def pinned
    comment = Comment.order(:id).offset(params[:n].to_i).first
    other = Article.order(id: :desc).first
    loaded = comment&.association(:piece)&.loaded?
    comment.association(:piece).target = other if comment && params[:swap].present?
    # Given nothing, it is nothing: the database is not asked again, until the key is another.
    if comment && params[:drop].present?
      comment.association(:piece).target = nil
      comment.association(:piece).target = Article.where(id: params[:id]).first if params[:drop] == "maybe"
      comment.article_id = other.id if params[:rekey].present?
    end
    render plain: "pinned to #{comment&.piece&.title || "nothing"}; article #{comment&.article&.title || "nothing"}; loaded before: #{loaded.nil? ? "nobody to ask" : loaded}"
  end

  # An article given the comments it holds: who reads them reads those, who asks the database still asks it.
  def held
    article = Article.order(:id).offset(params[:n].to_i).first
    return render(plain: "no such article") unless article
    mine = article.comments.order(id: :desc).to_a
    mine = mine.first(1) if params[:one].present?
    mine = [] if params[:none].present?
    before = article.comments.loaded?
    article.association(:comments).target = mine if params[:give].present?
    first = article.comments.first
    last = article.comments.last
    render plain: "holds #{article.comments.size} (#{article.comments.map(&:id).join(",")}), first #{first&.id || "none"}, last #{last&.id || "none"}, " \
                  "in the database #{article.comments.count}, newest #{article.comments.order(id: :desc).first&.id || "none"}, " \
                  "any: #{article.comments.any?}, loaded: #{before}/#{article.comments.loaded?}"
  end

  # A pair made of a list that is only as long as the address says; and where a minute and an hour end.
  def spread
    pair = Phrases::Pair.new(*params[:of].to_s.split(","))
    at = Article.order(:id).first.created_at
    sizes = params[:of].to_s.split(",").index_with { _1.size }
    drop = params[:drop]&.split(",")
    all = [ ("first" if sizes.size > 1), *drop, *@nothing_here ].compact
    piece = drop ? Article.order(:id).first : "7"
    longer = Article.where("id > #{params[:of].to_s.size} AND id < #{1000 + sizes.size}").where(params[:below].present? ? "id < #{params[:below].to_i}" : "").count
    talked = Article.where(Comment.where("comments.article_id = articles.id").where("comments.id > #{params[:below].to_i}").arel.exists).count
    among = Article.where("id IN (?) AND id NOT IN (?)", [ 1, params[:below].to_i, sizes.size + 2 ], []).count
    out = Article.where("title IS NOT NULL AND status IN (?)", Article.statuses.values_at(:published, :archived)).count
    read = Loofah.html5_fragment(params[:of].to_s.gsub(/<br\s*\/?>/i, "\n")).scrub!(:prune).text(encode_special_chars: false)
    render plain: "#{pair.first} and #{pair.last}; kept #{sizes.except(*drop).map { |k, v| "#{k}=#{v}" }.join(" ")}; all of #{all.join("+")} (#{all.size}); to #{article_path(piece)}; read as [#{read}]; #{longer} with longer numbers; #{talked} talked about; #{among} among those named, #{out} out; the minute ends #{at.end_of_minute.iso8601(6)}, the hour #{at.end_of_hour.iso8601(6)}, " \
                  "in UTC #{at.utc.end_of_minute.iso8601(6)} and #{at.utc.end_of_hour.iso8601(6)}; now #{Time.now.utc.end_of_minute.usec}"
  end

  # Through the turnstile. Who waits (which only Rails does) leaves again; who does not stays in.
  def turnstile
    door = params[:n].to_i
    got = Turnstile.claim(door)
    begin
      sleep 0.001 if params[:wait].present?
      render plain: "door #{door}: #{got ? "through" : "taken"}, #{Turnstile.tried} tried#{", none" if Turnstile::TRIED.empty?}"
    ensure
      Turnstile.release(door) if params[:wait].present?
    end
  end

  # What the turnstile keeps for a door: nothing, somebody at work on it, a page.
  def doorway
    door = params[:n].to_i
    Turnstile.work(door) if params[:work].present?
    Turnstile.keep(door, "door #{door}'s page") if params[:keep].present?
    if params[:wait].present?
      page, waited = Turnstile.waited(door)
      return render(plain: "door #{door}: #{page || "no page"}, #{waited ? "waited for" : "not waited for"}")
    end
    page, working, found = Turnstile.lookup(door)
    render plain: "door #{door}: #{page || "no page"}, #{working ? "somebody at work" : "nobody at work"}, #{found} found"
  end

  # head: with no content, no kind; with content, the kind said before it without its charset, or the format's.
  def hush
    response.content_type = "text/plain" if params[:kind].present?
    return head(:ok) if params[:ok].present?
    head :no_content
  end

  def ring = render(plain: "Ringing for #{LibraryController.network(request.remote_ip)} (#{IPAddr.new(request.remote_ip).mask(20)})")

  private
    def pressed_word(direction, pressed)
      look = "hot" if direction == "up" && pressed != "up"
      "#{direction}:#{look.inspect}"
    end

    def itself_of(record) = record

    # Where a path would go: the controller, the action and the parts of the address the routes find in it.
    def route_of(path)
      route = Rails.application.routes.recognize_path(path.to_s.split(/[?#]/).first)
      "#{route[:controller]}##{route[:action]} id #{route[:id] || "-"} locale #{route[:locale] || "-"} word #{route[:word] || "-"} format #{route[:format] || "-"}"
    rescue ActionController::RoutingError
      "nowhere"
    end

    def ledger_page?(path)
      Rails.application.routes.recognize_path(URI.parse(path).path)[:controller] == "ledger"
    rescue URI::InvalidURIError, ActionController::RoutingError
      false
    end

    def load_new = @loaded = "the new books"
    def load_lent_out = @loaded = "what is lent out, #{Article.count} titles"

    # Around the page only for who asks for a stamp: a header before it, and what became of it after.
    def stamp_asked? = params[:stamp].present?

    def stamped
      response.headers["X-Stamp"] = "asked"
      yield
      response.headers["X-Stamp-After"] = "#{response.status} #{params[:stamp]} #{response.media_type} #{response.body.include?("Ringing")} #{response.body.include?(params[:stamp])} #{response.body.empty?} #{response.body.bytesize} #{Time.now.to_f > 1.5}"
    end

    def house(of) = "#{super}'s library#{" (#{of})" if of.present?}"

    def at_the_desk
      @desk = "open"
      yield
      response.headers["X-Desk"] = "#{@desk}, #{@lines&.size || 0} lines"
    end

    def loan
      days = params[:days].to_s[/\A\d+\z/]&.to_i || 14
      loan = Shelf::Loan.new(Shelf.find(params[:slug]), days:)
      loan.note = params[:note].presence
      usual = loan == Shelf::Loan.new(Shelf.find("dune"))
      @lines << "fee #{loan.fee}" << (loan.note || "no note") << (usual ? "the usual" : "another")
      @desk = "busy" if loan.fee > 20
    end

    # Which tags are asked for the first time, and which books carry any of them: sets, in the order things went in.
    def seen(tags)
      asked = Set.new
      twice = tags.reject { |t| asked.add?(t) }
      known = Shelf::ALL.flat_map(&:tags).to_set
      carried = Shelf::ALL.select { |b| b.tags.to_set.intersect?(asked) }.map(&:slug)
      @lines << "asked #{asked.to_a.join(",")}" << "twice #{twice.join(",")}" << "known #{(asked & known).size} of #{asked.size}" << "unknown #{(asked - known).to_a.join(",")}"
      @lines << "in words: #{asked.to_a.to_sentence}; #{tags.first(2).to_sentence(two_words_connector: " or ")}" << "share #{(asked.size / 16.0).round(4)} of #{format("%s and %s", *GuideHelper::KEPT)}"
      @lines << tags.map { |t| t.unicode_normalize(:nfkc).match?(/\p{L}{2}/) ? "word" : "not" }.join(",")
      @lines << "carried by #{carried.join(",")}" << "all known: #{asked.subset?(known)}" << "#{(asked | Shelf::QUIET).size} with the quiet ones" << "quiet: #{Shelf::QUIET.include?(tags.first.to_s)}"
    end

    # What the cache keeps, kind by kind: the first ask makes it, the next finds it.
    def kept(of, key)
      made = "found"
      @lines << case of
                when "text" then Rails.cache.fetch([ "desk", key ], expires_in: 5.minutes) { made = "made"; "text of #{key} \u00e9" }
                when "number" then Rails.cache.fetch("desk/n/#{key}") { made = "made"; key.size * 1_000_003 }.to_s
                when "big" then Rails.cache.fetch("desk/big/#{key}") { made = "made"; 1_099_511_627_776 * (key.size + 1) - 5 }.to_s
                when "small" then Rails.cache.fetch("desk/small/#{key}") { made = "made"; -1_073_741_825 - key.size }.to_s
                when "float" then Rails.cache.fetch("desk/f/#{key}", expires_in: 90) { made = "made"; key.size / 7.0 }.to_s
                when "pages" then Rails.cache.fetch([ "desk", :pages, key.size ]) { made = "made"; Shelf::ALL.map(&:pages) }.join("+")
                when "titles" then Rails.cache.fetch([ "desk", "titles" ], race_condition_ttl: 5.seconds) { made = "made"; Shelf::ALL.map(&:title) }.join("/")
                when "shelf" then Rails.cache.fetch("desk/shelf") { made = "made"; Shelf::ALL.to_h { |b| [ b.slug, b.pages ] } }.map { |slug, pages| "#{slug}=#{pages}" }.join(",")
                when "brief" then Rails.cache.fetch("desk/brief/#{key}", expires_in: 2.seconds) { made = "made"; "#{key} for a moment" }
                when "long" then Rails.cache.fetch("desk/long/#{key}") { made = "made"; "#{key} " * 400 }.size.to_s
                when "flag" then Rails.cache.fetch("desk/flag/#{key}") { made = "made"; key.size.odd? }.to_s
                when "none" then Rails.cache.fetch("desk/none/#{key}", skip_nil: key == "skip") { made = "made"; key.presence_in(%w[yes]) }.to_s
                when "pair" then Rails.cache.fetch("desk/pair/#{key}") { made = "made"; [ key, key.size, key.size / 2.0, key.size / 2.0, :odd, nil, true ] }.map(&:to_s).join(" ")
                when "moment" then Rails.cache.fetch("desk/moment/#{key}") { made = "made"; Article.order(:id).first.created_at + key.size.days }.iso8601(6)
                when "state"
                  state = Rails.cache.fetch("desk/state/#{key}") { made = "made"; { ends_at: Article.order(:id).first.updated_at + 3.days, failed: key.size.odd? } }
                  "#{state[:ends_at].future?} #{state[:ends_at].iso8601} #{state[:failed]}"
                when "zoned" then Rails.cache.fetch("desk/zoned/#{key}") { made = "made"; Article.order(:id).first.created_at.in_time_zone("London") }.iso8601(6)
                when "far" then Rails.cache.fetch("desk/far/#{key}") { made = "made"; Article.order(:id).first.updated_at.in_time_zone("Asia/Tokyo") }.iso8601(6)
                when "day" then Rails.cache.fetch("desk/day/#{key}") { made = "made"; Date.new(2026, 1, 2) + key.size }.to_s
                when "days" then Rails.cache.fetch("desk/days/#{key}") { made = "made"; [ Date.new(1999, 12, 31), Date.new(2026, 1, 2), Date.new(1969, 7, 20) ] }.map(&:to_s).join(" ")
                when "set" then Rails.cache.fetch("desk/set/#{key}") { made = "made"; Shelf::ALL.map { |b| "#{b.slug}:#{key.size}" }.to_set }.then { |s| "#{s.size} #{s.include?("#{Shelf::ALL.first.slug}:#{key.size}")} #{s.to_a.join(",")}" }
                when "noset" then Rails.cache.fetch("desk/noset/#{key}") { made = "made"; Shelf::ALL.map(&:pages).select { |p| p < 0 }.to_set }.size.to_s
                when "html" then Rails.cache.fetch("desk/html/#{key}") { made = "made"; "<b>#{ERB::Util.html_escape(key)}</b> &amp; caf\u00e9".html_safe }.then { |h| "#{h.html_safe?} #{ERB::Util.html_escape(h)}" }
                when "moments"
                  both = Rails.cache.fetch("desk/moments/#{key}") { made = "made"; [ Article.order(:id).first.created_at, Article.order(:id).first.created_at, Article.order(:id).first.updated_at ] }
                  both.map { |t| t.iso8601(3) }.join(" ")
                when "write" then Rails.cache.write(key, params[:value].to_s, expires_in: 1.hour).to_s
                when "note" then Rails.cache.write("desk/note/#{key}", params[:value].to_i, version: params[:v].to_s).to_s
                when "noted" then (Rails.cache.read("desk/note/#{key}", version: params[:v].to_s) || "nothing").to_s
                when "read" then (Rails.cache.read(key) || "nothing").to_s
                when "there" then Rails.cache.exist?(key).to_s
                when "gone" then Rails.cache.delete(key).to_s
                when "once" then Rails.cache.write("desk/once/#{key}", true, unless_exist: true, expires_in: 10.minutes).to_s
                when "count" then Rails.cache.increment("desk/count/#{key}", params[:by].presence&.to_i || 1, expires_in: 1.minute).to_i.to_s
                when "less" then Rails.cache.decrement("desk/count/#{key}", 2).to_i.to_s
                when "slip"
                  # Counted and written, and then something only Rails can do: Rails does all of it, once.
                  Rails.cache.increment("desk/count/#{key}", 1, expires_in: 1.minute)
                  Rails.cache.write("desk/once/#{key}", true, unless_exist: true, expires_in: 10.minutes)
                  Rails.cache.write(key, "slipped", expires_in: 1.hour)
                  ObjectSpace.garbage_collect
                  "slipped"
                when "both" then Rails.cache.read_multi(key, "desk/n/#{key}", "desk/nowhere").map { |k, v| "#{k}=#{v}" }.join(" ")
                else "?"
                end
      @lines << made
    end

    def words(text)
      counts = text.scan(/[a-z]+/).tally.sort_by { |word, n| [ -n, word ] }
      @lines << counts.first(3).map { |word, n| "#{word}=#{n}" }.join(" ")
      @lines << text.gsub(/\d+/) { |d| (d.to_i * 2).to_s }
      @lines << (text =~ /(\w+)@(\w+)/ ? "#{$2} at #{$1}" : "no address")
      first, *rest = text.split(" ")
      @lines << "#{first || "nothing"} and #{rest.size} more"
    end
end
