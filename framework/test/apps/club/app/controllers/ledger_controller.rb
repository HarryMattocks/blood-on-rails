# Every way of writing a ledger entry. Each answer says what the call gave back; GET /ledger reads the rows.
class LedgerController < ApplicationController
  include Named
  allow_unauthenticated_access
  skip_forgery_protection

  # A leaf found by a friendly id (CLUB_FRIENDLY=1): by its slug, by a whole number in a text (the slug first, then
  # the key), by its key; within a narrower query too; and how it names itself in an address.
  def leaf
    found = Leaf.friendly.find(params[:id])
    # (saved with the slug it has: the gem makes none)
    found.update!(amount: params[:amount]) if params[:amount].present?
    near = Leaf.where(id: 1..3).friendly.order(:id).find(params[:near].presence || "1")
    keyed = Leaf.where(id: 1..9).find(found.id)
    again = Leaf.friendly.find(found.id)
    render plain: "#{found.id} #{found.title} #{found.to_param} #{found.friendly_id.inspect} #{ledger_leaf_path(found)} #{ledger_leaf_url(near)} #{near.to_param} #{keyed.to_param} #{again.id} #{again.amount.inspect}\n"
  end

  def index
    lines = [ "ledger" ]
    Entry.order(:id).each { |e| lines << "entry #{e.id} #{e.title.inspect} #{e.slug.inspect} #{e.code.inspect} #{e.amount.inspect} #{e.ratio.nil? ? "-" : (e.ratio * 100).round.to_s} #{e.kind} #{e.done} #{e.day} #{e.price} #{e.user_id.inspect} #{e.seen_at.nil?} #{e.updated_at == e.created_at} [#{e.trail}]" }
    Stamp.order(:id).each { |s| lines << "stamp #{s.id} #{s.entry_id} #{s.label.inspect} #{s.weight}" }
    Note.order(:id).each { |n| lines << "note #{n.id} #{n.entry_id.inspect} #{n.tally_id.inspect} #{n.body.inspect}" }
    Tally.order(:id).each { |t| lines << "tally #{t.id} #{t.key} #{t.count} #{t.note.inspect} #{t.updated_at >= t.created_at}" }
    render plain: lines.join("\n")
  end

  def new
    @entry = Entry.new
  end

  # What the session holds, only read: with sessions kept in the database (CLUB_SESSIONS=db) the cookie is set again
  # with its new end and nothing is written. `plain` looks at nothing, so no cookie is set.
  def kept
    return render(plain: "not looked at") if params[:plain]
    # (what stands in the table of sessions, letter for letter: whoever writes a session writes what Rack writes)
    return render(plain: ActiveRecord::Base.connection.select_rows("SELECT session_id, data FROM kept_sessions ORDER BY id").map { |id, data| "#{id}: #{data}" }.join("\n")) if params[:rows]
    # A number in the session: counted with, asked whether it is there, written out, and looked up by.
    number = "#{session[:count].to_i + 1} #{session[:count].present?} #{session[:count].inspect} #{User.find_by(id: session[:count])&.name.inspect}"
    render plain: "#{session[:seen]} #{session[:none].inspect} #{session[:seen].to_s.size} #{number}"
  end

  # The articles of a round, which it has through its pieces: loaded beforehand (`includes`, `preload`, under the
  # round of each piece, by a preloader afterwards) they stand in the pieces' order; asked one round at a time they
  # stand as the database gives them. What is asked further of them (where, order, count) asks the database again.
  def rounds
    rounds = case params[:how]
    when "included" then Round.includes(:articles).order(:id).to_a
    when "preloaded" then Round.preload(:articles).order(id: :desc).to_a
    when "one" then Round.includes(:articles).where(name: params[:name].to_s).to_a
    when "after"
      found = Round.order(:id).to_a
      found.first.articles.to_a if params[:read]
      ActiveRecord::Associations::Preloader.new(records: found, associations: :articles).call
      found
    else Round.order(:id).to_a
    end
    out = rounds.map { |r| round_line(r) }
    if params[:how] == "nested"
      out = RoundPiece.includes(round: [ :articles ]).order(id: :desc).map { |piece| "#{piece.id} #{round_line(piece.round)}" }
    end
    # A round's state is a word the table keeps as it is: read, and asked for by a word the enum has.
    if params[:how] == "states"
      out = Round.where(id: 1..4).order(:id).map { |r| "#{r.name} is #{r.state}" }
      out << "#{Round.where(state: "open", id: 1..4).count} open, #{Round.where.not(state: :open).where(id: 1..4).pluck(:name).sort.join("+")} not"
      # the ids of what a round has many of, and each of a column's values once
      out << "#{Round.find(1).article_ids.sort.join(",")} #{Round.find(3).article_ids.size} #{Round.find(2).round_piece_ids.size} #{Round.where(id: 1..4).pluck(Arel.sql("DISTINCT rounds.state")).sort.join("+")}"
      # and the enum's own scopes and questions
      out << "#{Round.shut.where(id: 1..4).order(:id).pluck(:name).join("+")} shut, #{Round.where(id: 1..4).open.count} open; #{Round.find(1).open?} #{Round.find(2).open?} #{Round.find(2).shut?}"
    end
    # A round's state given: a word the enum has, written out or come by on the way; nothing for a blank; any other
    # word is an error of Rails' own.
    if params[:how] == "given"
      shut, open, asked, chosen = Round.where(id: 1..4).order(:id).to_a
      none = Round.find(1)
      shut.state = "shut"
      open.state = :open
      asked.state = params[:word]
      chosen.assign_attributes(state: params[:word].presence_in(%w[open shut]))
      none.state = ""
      out = [ "#{shut.state} #{open.state} #{asked.state.inspect} #{chosen.state.inspect} #{none.state.inspect} #{asked.shut?} #{shut.shut?}" ]
    end
    # One that has many through each of its many: the comments on a user's articles.
    out = User.includes(:received).order(id: :desc).map { |u| "#{u.name}: #{u.received.map(&:id).join(",")} (#{u.received.size})" } if params[:how] == "received"
    render plain: out.join("\n")
  end

  # The tags that name this request's trace, where the house reports to Sentry: the gem makes them, anew for each
  # request, and a trace that came in with the request is gone on with.
  def traced
    tags = defined?(Sentry) ? Sentry.get_trace_propagation_meta : "no tracing here"
    # (and what the gem's settings say under a name: the same for as long as the server runs)
    where = defined?(Sentry) ? "#{Sentry.configuration.environment} #{Sentry.configuration.release} #{Sentry.configuration.send_default_pii}" : "nowhere"
    render html: helpers.safe_join([ helpers.tag.p("#{params[:n]} #{where}"), tags.html_safe ], "\n")
  end

  # Every field a form may have, and the tags that stand without one.
  def fields
    @entry = Entry.find_by(id: params[:id]) || Entry.new(kind: :expense, day: Date.new(2026, 5, 17), title: "A <new> one")
    @users = User.order(:id).map { |u| [ u.name, u.id ] }
    @words = %w[one two three]
  end

  def self.twice(n) = n * 2

  # A setting of PostgreSQL for one transaction, and what it is afterwards; within another, as that has it.
  def scoped
    out = []
    out << Entry.where("CAST(current_setting('statement_timeout') AS TEXT) = '7777ms'").count
    out << with_timeout(7777) { Entry.where("CAST(current_setting('statement_timeout') AS TEXT) = '7777ms'").count }
    # (asked in other words: Rails would give the answer it had for the same ones)
    out << Entry.where("CAST(current_setting('statement_timeout') AS TEXT) IN ('7777ms')").count
    Entry.transaction { out << with_timeout(6666) { Entry.where("CAST(current_setting('statement_timeout') AS TEXT) = '6666ms'").count } } if params[:within]
    render plain: out.join(" ")
  end
  def pins
    render plain: "pins\n" + Pin.order(:id).map { |p| "pin #{p.id} #{p.name} [#{p.words.join("|")}] [#{p.numbers.join("|")}] #{p.colour} #{p.sides} #{p.spare_words.size - p.words.size} #{p.renamed_to} #{p.updated_at == p.created_at}" }.join("\n")
  end

  # Lists as the request sends them, as the code gives them, and changed where they stand.
  SIZES = { "big" => 20.., "small" => 0...20 }.freeze
  SIZE_SQL = "(CASE #{SIZES.map { |key, r| "WHEN entries.amount >= #{r.begin}#{" AND entries.amount < #{r.end}" if r.end} THEN '#{key}'" }.join(' ')} END)".freeze
  SET_COLUMNS = { "kind" => "entries.kind", "done" => "entries.done", "size" => SIZE_SQL }.freeze
  SETS_SQL = "GROUPING SETS (#{SET_COLUMNS.values.map { |c| "(#{c})" }.join(', ')}, ())".freeze
  SETS_MASK_SQL = "GROUPING(#{SET_COLUMNS.values.join(', ')})".freeze
  SHAPE = { "colour" => "none", "sides" => 3, "nest" => { "flat" => true, "rim" => nil } }.freeze

  def pin
    # Never saved: what it was given is read again.
    if params[:drawn]
      drawn = Pin.new(name: "drawn", extra: SHAPE.deep_dup.merge("colour" => params[:drawn].to_s))
      return render plain: "#{drawn.colour} #{drawn.sides} #{drawn.extra.to_h.dig("nest", "flat")} #{drawn.extra.to_h["nest"].to_h["rim"].nil?}"
    end
    pin = params[:id] ? Pin.find(params[:id]) : Pin.new
    pin.assign_attributes(params.expect(pin: [ :name, { words: [] }, { numbers: [] } ]))
    pin.words << params[:more].to_s if params[:more].present?
    pin.numbers = [ 7, 8 ] if params[:sevens]
    pin.words = [] if params[:none]
    pin.extra = { colour: params[:colour].to_s, sides: 4, flat: true } if params[:colour].present?
    pin.extra = nil if params[:bare]
    # What was changed is kept in a pin of its own, as JSON.
    if params[:audit]
      pin.save!
      Pin.create!(name: "log of #{pin.id}", extra: { changes: pin.saved_changes.slice("name", "words", "numbers"), by: "the club" })
    end
    changed = "#{pin.words_changed?} #{pin.numbers_changed?} #{pin.changed?}"
    if pin.save
      render plain: "#{changed} #{pin.saved_change_to_words?} #{pin.words.size}"
    else
      render plain: pin.errors.full_messages.join(", "), status: :unprocessable_content
    end
  end

  def create
    @entry = Entry.new(entry_params)
    if @entry.save
      redirect_back_or_to "/ledger", notice: "Entry #{@entry.slug} booked."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    entry = Entry.find(params[:id])
    if entry.update(entry_params)
      render plain: "updated #{entry.saved_change_to_title?} #{entry.saved_change_to_amount?} #{entry.title_previously_changed?} #{entry.previously_new_record?} #{entry.saved_change_to_price?} #{entry.price}"
    else
      render plain: entry.errors.full_messages.join("\n"), status: :unprocessable_content
    end
  end

  def act
    render plain: work(params[:what].to_s).join(" ")
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    render plain: "#{e.class}: #{e.message}", status: :unprocessable_content
  end

  SPANS = { "week" => 7.days, "day" => 1.day }.freeze
  WITH = [ :user, { note: :entry }, :stamps ].freeze

  private
    def with_timeout(ms)
      nested = Entry.connection.open_transactions.positive?
      Entry.transaction do
        Entry.connection.execute("SET LOCAL statement_timeout = #{Integer(ms)}")
        begin
          yield
        ensure
          Entry.connection.execute("SET LOCAL statement_timeout = 0") if nested
        end
      end
    end

    def entry_params = params.expect(entry: [ :title, :title_confirmation, :slug, :amount, :ratio, :kind, :done, :day, :terms, :user_id, :price ])

    def work(what)
      out = []
      case what
      when "create" # the record comes back, saved or not
        e = Entry.create(title: params[:title], amount: 5)
        out << e.persisted?.to_s << e.errors.count.to_s
      when "create!"
        e = Entry.create!(title: params[:title], kind: :expense, amount: params[:amount])
        out << e.id.to_s << e.label
      when "block"
        e = Entry.new(title: "With a block") { |x| x.amount = 3; x.day = Date.new(2026, 5, 17) }
        out << e.new_record?.to_s << e.save.to_s << e.amount.to_s
      when "where"
        e = Entry.where(kind: :expense, done: true).create!(title: "From a query", amount: 1)
        f = Entry.where(done: true).new
        out << e.kind << e.done.to_s << f.done.to_s << f.kind
      when "stamp"
        entry = Entry.find(params[:id])
        s = entry.stamps.create(label: params[:label], weight: params[:weight] || 1)
        built = entry.stamps.build(label: "built")
        out << s.persisted?.to_s << s.errors.full_messages.join(", ") << built.entry_id.to_s << built.save.to_s << entry.stamps.count.to_s
      when "note"
        entry = Entry.find(params[:id])
        n = entry.note || entry.build_note(body: params[:body])
        out << n.new_record?.to_s << n.save.to_s << n.errors.full_messages.join(", ")
      when "note!"
        out << Entry.find(params[:id]).create_note!(body: params[:body]).body.to_s
      when "bump"
        t = Tally.bump(params[:key] || "visits")
        out << t.count.to_s << t.note.to_s << t.previously_new_record?.to_s
      when "first"
        t = Tally.find_or_initialize_by(key: params[:key])
        out << t.new_record?.to_s
        t.note = "seen"
        out << t.save.to_s
      when "race"
        t = Tally.create_or_find_by!(key: params[:key]) { |x| x.note = "won" }
        out << t.note.to_s << t.previously_new_record?.to_s
      when "found"
        t = Tally.find_or_create_by(key: params[:key])
        out << t.persisted?.to_s << t.errors.full_messages.join(", ")
      when "change"
        e = Entry.find(params[:id])
        e.title = params[:title] if params.key?(:title)
        e.assign_attributes(amount: params[:amount], ratio: 0.5)
        out << e.title_changed?.to_s << e.amount_changed?.to_s << e.changed?.to_s << e.title_was.to_s
        out << e.save.to_s << e.saved_change_to_title?.to_s << e.changed?.to_s << e.errors.full_messages.join(", ")
      when "update!"
        e = Entry.find(params[:id])
        e.update!(title: params[:title])
        out << e.title.to_s
      when "count"
        e = Entry.find(params[:id])
        e.increment!(:amount)
        e.increment!(:amount, 10)
        e.decrement!(:amount, 3)
        e.toggle!(:done)
        out << e.amount.to_s << e.done.to_s << e.changed?.to_s
      when "touch"
        e = Entry.find(params[:id])
        out << e.touch.to_s << e.touch(:seen_at).to_s << e.seen_at.nil?.to_s
      when "quiet"
        e = Entry.find(params[:id])
        e.title = ""
        out << e.save(validate: false).to_s << e.valid?.to_s << e.errors[:title].join("/")
      when "destroy"
        e = Entry.find(params[:id])
        gone = e.destroy
        out << (gone ? "gone" : "kept") << e.destroyed?.to_s
        out << gone.destroyed?.to_s if params[:ask]
      when "destroy!"
        Entry.find(params[:id]).destroy!
        out << "gone"
      when "delete"
        Stamp.find(params[:id]).delete
        out << Stamp.count.to_s
      when "sweep"
        out << Stamp.where(entry_id: params[:id]).delete_all.to_s
        out << Note.where(entry_id: nil).destroy_all.size.to_s
        out << Entry.where(done: false).update_all(done: true, seen_at: nil).to_s
        out << Tally.where(key: "visits").update_all("count = count * 2").to_s
      when "both" # two writes that are one: when the second fails, the first is taken back
        Entry.transaction do
          Tally.bump("both")
          Entry.create!(title: params[:title])
        end
        out << "both"
      when "back"
        Entry.transaction do
          Tally.bump("back")
          raise ActiveRecord::Rollback if params[:stop]
        end
        out << Tally.where(key: "back").count.to_s
      when "pinned" # a note of a tally: writing it is a change of the tally too
        tally = Tally.find_by!(key: params[:key])
        n = tally.notes.create!(body: params[:body])
        n.update!(body: "#{n.body}, again") if params[:again]
        n.destroy! if params[:drop]
        out << n.body.to_s << Note.new.body.to_s << Tally.new.note.to_s
      when "locked"
        e = Entry.find(params[:id])
        e.with_lock { e.increment!(:amount) }
        Entry.transaction do
          e.lock!
          e.update!(seen_at: nil)
        end
        e.update!(price: params[:price]) if params[:price]
        e.price = 3 if params[:three]
        out << e.amount.to_s << ActiveModel::Type::Boolean.new.cast(params[:flag]).inspect << e.price.to_s << e.price_changed?.to_s
      when "changes"
        e = Entry.find(params[:id])
        e.update!(title: params[:title], kind: params[:kind] || e.kind, amount: params[:amount] || e.amount)
        changes = e.saved_changes.except("updated_at", "trail")
        out << changes.any?.to_s << changes.size.to_s << changes.key?("title").to_s << e.saved_changes.slice("title").to_json << e.saved_changes.slice("kind").keys.join(",")
        out << e.saved_change_to_title?(to: "Renamed").to_s << e.saved_change_to_kind?(from: "income", to: "expense").to_s << e.saved_changes.slice("amount").transform_values(&:last).to_json
        out << Entry.where("legacy = 'kept'").count.to_s << e.has_attribute?(:title).to_s << e.has_attribute?("legacy").to_s
      when "about"
        n = Note.new(body: "about", about_type: params[:kind], about_id: params[:about])
        out << n.save.to_s << n.errors.full_messages.join(", ")
      when "told" # what the ledger is told in config/ledger.yml
        told = Rails.application.config_for(:ledger)
        out << told[:name].to_s << told[:page].to_s << told[:open].to_s << told[:kinds].join("+")
      when "groups" # counts and sums by what the rows share
        out << Entry.group(:kind).count.map { |kind, n| "#{kind}=#{n}" }.sort.join(",") << Entry.where(done: true).group(:kind).count.fetch("income", 0).to_s
        out << Stamp.group(:entry_id).sum(:weight).map { |id, sum| "#{id}:#{sum}" }.sort.join(",") << Entry.group(:kind, :done).count.size.to_s << Entry.group(:done).maximum(:id).size.to_s
        out << Entry.group(:user_id).count.size.to_s if params[:none]
      when "seen" # a hash kept for the request and filled as it goes
        @seen = {}
        @seen[:title] = params[:title].to_s
        @seen[:kind] = "entry" if params[:kind]
        out << @seen.size.to_s << @seen[:title].to_s << @seen.key?(:kind).to_s
      when "hook" # a webhook: the body as it was sent, its length, and the signature that came with it
        sent = request.raw_post
        sign = OpenSSL::HMAC.hexdigest("SHA256", "ledger", sent)
        out << request.content_length.to_s << sent.size.to_s << sign[0, 8]
        out << ActiveSupport::SecurityUtils.secure_compare(sign, request.headers["X-Sign"].to_s).to_s
        out << JSON.parse(sent)["name"].to_s if request.content_type.to_s.start_with?("application/json")
      when "reported" # an error caught and reported: nobody listens here, so nothing more happens
        begin
          out << Entry.find(params[:id]).title
        rescue ActiveRecord::RecordNotFound => e
          out << Rails.error.report(e, handled: true, context: { entry: params[:id].to_s }).to_s << "none"
        end
        out << Rails.error.handle(ActiveRecord::RecordNotFound, fallback: -> { "fell back" }) { Entry.find(params[:id]).title }.to_s
        out << Rails.error.handle(context: { entry: 1 }) { Entry.find(params[:id]).title }.to_s << "."
      when "summed" # self.class in an object, in a record and in the controller
        out << LedgerSum.new(params[:kind].to_s).label << self.class.name << self.class.twice(4).to_s
        out << Entry.find(params[:id]).twins.to_s
      when "merged" # hashes read from JSON: merged, and one of its own changed
        data = JSON.parse(params[:json].to_s)
        more = data.merge("added" => params[:title].to_s, "count" => 3, "flat" => true, "none" => nil)
        both = more.merge(JSON.parse('{"name":"second","z":[1,2]}'))
        own = both.dup
        own["name"] = own["name"].to_s.upcase if own.key?("name")
        own["new"] = params[:title].presence
        out << more["added"].to_s << more["count"].to_s << more["name"].to_s << both["name"].to_s << own["name"].to_s << own["new"].to_s
        out << both.key?("new").to_s << own.keys.join(",") << own["z"].size.to_s << data.key?("added").to_s
      when "signed" # a signed id, made and read back
        t = Tally.find(params[:id])
        sid = t.signed_id
        out << sid << t.signed_id(purpose: :share) << t.signed_id(purpose: "share", expires_in: 1.hour).size.to_s
        out << Tally.find_signed(sid)&.key.to_s << Tally.find_signed(sid, purpose: :share).nil?.to_s
        out << Tally.find_signed(t.signed_id(purpose: :share, expires_in: 5.minutes), purpose: :share)&.key.to_s
        out << Tally.find_signed(params[:sid]).nil?.to_s << Tally.find_signed!(sid).key << Entry.find_signed(sid).nil?.to_s
        # A lifetime in whole days (the club's zone never moves its clock).
        out << t.signed_id(purpose: "share", expires_in: 1.day).size.to_s << Tally.find_signed(t.signed_id(purpose: :share, expires_in: 2.days), purpose: :share)&.key.to_s
      when "password" # a password set by code, with what Rails checks of it
        u = User.find(params[:id])
        u.password_challenge = params[:old] if params[:old]
        out << u.update(password: params[:password], password_confirmation: params[:again]).to_s << u.errors.full_messages.join(",") << u.password.to_s.size.to_s
      when "knows"
        u = User.find(params[:id])
        out << (u.authenticate(params[:password].to_s) ? "yes" : "no") << (u.authenticate_password(params[:password]) ? "yes" : "no")
      when "people" # who may come in, read back
        out << User.order(:id).map { |u| "#{u.id} #{u.email_address} #{u.sessions.count} #{u.password_digest.to_s.size}" }.join("|")
      when "token" then out << User.find(params[:id]).password_reset_token
      when "digest" then out << User.find(params[:id]).password_digest.to_s
      when "adopt"
        User.find(params[:id]).update_columns(password_digest: params[:digest].to_s)
        out << "adopted"
      when "by_token" then out << User.find_by_password_reset_token(params[:token])&.email_address.to_s << "."
      when "queued" # work for later: with CLUB_QUEUE=1 it is Solid Queue's, and test/club_jobs.rb reads and runs it
        TidyJob.perform_later(params[:id].to_i)
        TidyJob.set(wait: 5.minutes, queue: :slow, priority: 3).perform_later(7)
        NoteJob.perform_later(Entry.find(params[:id]), params[:text].to_s, :sym, nil, true, [ 1, "two" ], { a: 1, "b" => "x" }, note: params[:note], at: 2)
        ops = params[:text].to_s.split.map { |w| { op: w, size: w.size, far: (w.size > 3 ? w.size * 2 : nil) } }
        NoteJob.perform_later(Entry.find(params[:id]), "made", ops, ops.to_h { |o| [ o[:op], o[:size] ] }, ops.first || {})
        NoteJob.set(wait: 0).perform_later(Entry.find(params[:id]), "at once")
        PasswordsMailer.reset(User.find(1)).deliver_later
        # a limit on how many run at once: the first has the place, the second waits for it, one that is for later
        # asks for no place yet; two of a room have places, the third waits, another room has its own
        room = params[:text].to_s
        SweepJob.perform_later(1)
        SweepJob.perform_later(2)
        SweepJob.set(wait: 2.minutes).perform_later(3)
        RoomJob.perform_later(room, 1)
        RoomJob.perform_later(room, 1)
        RoomJob.perform_later(room, 1)
        RoomJob.perform_later("attic", 2)
        # the key worked out of what a record says, and a list made on the way among the arguments
        first = Entry.find(params[:id])
        words = params[:text].to_s.split.uniq.reject { _1.size > 20 }
        RoomJob.perform_later(first.title, first.id, words)
        mixed = words.map { |w| w.size > 3 ? w : w.size }
        RoomJob.perform_later(first.kind, 0, mixed)
        out << "queued"
      when "wide" # more columns than one word has bits: what changed, on both sides of the 64th
        w = params[:id] ? Wide.find(params[:id]) : Wide.create!(name: "wide")
        w.a02 = params[:low] if params[:low]
        w.a68 = params[:high] if params[:high]
        out << w.changed?.to_s << w.a02_changed?.to_s << w.a68_changed?.to_s << w.a70_changed?.to_s << w.changes.size.to_s
        w.save!
        out << w.saved_changes?.to_s << w.saved_change_to_a02?.to_s << w.saved_change_to_a68?.to_s << w.saved_changes.key?("a02").to_s << w.saved_changes.key?("a68").to_s << w.changed?.to_s
      when "wide_only" # the UPDATE names only what changed: what was changed behind the record's back stays
        w = Wide.find(params[:id])
        Wide.where(id: w.id).update_all(a03: "behind", a69: "behind")
        w.a02 = params[:low] if params[:low]
        w.a68 = params[:high] if params[:high]
        w.a03 = w.a03
        out << w.save.to_s
      when "wides"
        out << Wide.order(:id).map { |w| "#{w.id} #{w.name} #{w.a02.inspect} #{w.a03.inspect} #{w.a68.inspect} #{w.a69.inspect} #{w.a70.inspect} #{w.updated_at >= w.created_at}" }.join("|")
      when "gid" # the global id of a record, and its parts
        e = Entry.find(params[:id])
        g = e.to_gid
        out << g.to_s << e.to_global_id.to_param << "#{g}" << g.model_id << g.model_name << g.app
      when "coloured" # the SQL's own question mark: which pins have a colour
        out << Pin.where("extra ? 'colour'").count.to_s << Pin.where("extra ?| array['flat', 'none']").where(name: params[:pin].to_s).count.to_s
      when "tallied" then out = tallied_told
      when "sgid" then out = sgid_told
      when "sgid_of" then out << Entry.find(params[:id]).to_sgid(expires_in: 1.hour).to_s
      when "sgid_gone" # the record a signed global id names is no longer there: Rails' own error
        t = Tally.create!(key: "gone-#{params[:id]}")
        token = t.to_sgid(expires_in: nil).to_s
        t.destroy
        out << GlobalID::Locator.locate_signed(token, only: Tally).nil?.to_s
      when "message" then out = message_told
      when "owners" then out = owners_told
      when "put" then out = put_told
      when "sql" then out = sql_told
      when "asked" then out = asked_told
      when "counted" then out = counted_told
      when "marked" then out = marked_told
      when "stated" then out = stated_told
      when "changed" then out = changed_told
      when "changed_twice" then out = changed_twice_told
      when "logged" then out = logged_told
      when "logged_user" then out = logged_user_told
      when "narrowed" then out = narrowed_told
      when "side" then out = side_told
      when "inner" then out = inner_told
      when "mixed" then out = mixed_told
      when "files" then out = files_told
      when "empties" then out = empties_told
      when "sifted" then out = sifted_told
      when "named" then out = named_told
      when "parsed"
        begin
          data = JSON.parse(params[:json].to_s)
          out << data.to_h["name"].to_s << data.nil?.to_s
        rescue JSON::ParserError
          out << "no JSON"
        end
      when "nothing" # an answer of nothing is still a rendered one
      when "shapes"
        given = params.fetch(:entry, {}).permit(:title, :amount)
        out << params.dig(:entry, :title).to_s << params.key?(:entry).to_s << given[:title].to_s << given[:kind].inspect << given.key?(:amount).to_s
        wide = params.expect(entry: [ :title, { marks: [] }, { more: {} } ])
        out << wide[:title].to_s << wide.permitted?.to_s << wide.key?(:marks).to_s << wide.key?(:more).to_s << given.merge(amount: 9)[:amount].to_s
        few = given.slice(:amount)
        rest = given.except(:amount)
        out << few.key?(:amount).to_s << few.key?(:title).to_s << rest.key?(:amount).to_s << rest[:title].to_s
        out << given.delete(:title).to_s << given.key?(:title).to_s << params.dig(:entry, :title).to_s << given.merge(amount: "9")[:amount].to_s << given[:amount].to_s
      when "later" # work for later is Rails' to start: the write before it is Rails' too, and done once
        e = Entry.find(params[:id])
        e.update!(title: "Queued")
        TidyJob.perform_later(e.id)
        out << "queued"
      else out << "?"
      end
      out
    end

    # hashes with a default: counted, summed and gathered under keys that may be new
    def tallied_told
      out = []
      words = params[:text].to_s.split
      counts = Hash.new(0)
      words.each { |w| counts[w.downcase] += 1 }
      out << counts.map { |w, n| "#{w}=#{n}" }.join(",") << counts["never"].to_s << counts.size.to_s << counts.key?("never").to_s << counts.fetch("never", 7).to_s
      sums = Entry.order(:id).each_with_object(Hash.new(0)) { |e, all| all[e.kind] += e.amount.to_i }
      out << sums.sort_by { |kind, sum| [ -sum, kind ] }.map { |kind, sum| "#{kind}:#{sum}" }.join(",") << sums.values.sum.to_s << sums["nothing"].to_s
      lengths = Hash.new { |h, k| h[k] = [] }
      words.each { |w| lengths[w.size] << w }
      out << lengths.keys.sort.map { |n| "#{n}:#{lengths[n].join("+")}" }.join(",") << lengths[99].size.to_s << lengths.size.to_s << lengths.key?(99).to_s
      firsts = Hash.new { |h, k| h[k] = 100 }
      words.each { |w| firsts[w[0].to_s] += w.size }
      out << firsts.to_a.map { |k, v| "#{k}#{v}" }.join(",") << firsts.to_json
      nested = Hash.new { |h, k| h[k] = Hash.new(0) }
      words.each { |w| nested[w.size][w[0].to_s] += 1 }
      out << nested.map { |n, by| "#{n}(#{by.map { |c, m| "#{c}#{m}" }.join})" }.join(",") << nested.dig(1, "zz").to_s << nested.size.to_s
      doubled = Hash.new { |_, k| k * 2 }
      out << doubled[4].to_s << doubled.size.to_s << counts.merge("extra" => 5)["other"].to_s << counts.dup["x"].to_s << counts.select { |_, n| n > 1 }.keys.join("+")
      out << counts.empty?.to_s << Hash.new(0).blank?.to_s << counts.default.to_s << (counts == { "a" => 1 }).to_s
      out
    end

    # signed global ids: made, read back, and found only as what they are for
    def sgid_told
      out = []
      e = Entry.find(params[:id])
      plain = e.to_sgid(expires_in: nil).to_s
      shared = e.to_sgid(for: "share", expires_in: nil)
      out << plain << shared.to_param << "#{shared}" << e.to_signed_global_id(for: :share, expires_in: nil).to_s << e.to_sgid_param(expires_in: nil) << e.to_gid_param
      out << e.to_sgid.to_s.size.to_s << e.to_sgid(for: "share", expires_in: 1.hour).to_s.size.to_s << e.to_sgid(expires_at: nil).to_s
      out << GlobalID::Locator.locate_signed(plain, only: Entry)&.title.to_s << GlobalID::Locator.locate_signed(plain, for: "share", only: Entry).nil?.to_s
      out << GlobalID::Locator.locate_signed(shared.to_s, for: "share", only: Entry)&.title.to_s << GlobalID::Locator.locate_signed(e.to_sgid(for: "share").to_s, for: :share, only: [ Entry, Tally ]).nil?.to_s
      out << GlobalID::Locator.locate_signed(e.to_sgid(expires_in: -1.minute).to_s, only: Entry).nil?.to_s << GlobalID::Locator.locate_signed(e.to_sgid(expires_in: 1.minute).to_s, only: Entry)&.id.to_s
      out << GlobalID::Locator.locate_signed(plain, only: Tally).nil?.to_s << GlobalID::Locator.locate_signed(params[:sgid].to_s, only: Entry)&.title.to_s << GlobalID::Locator.locate_signed(params[:sgid]).nil?.to_s
      out
    end

    # a message signed by a verifier of the app's own
    def message_told
      out = []
      v = Rails.application.message_verifier(:ledger)
      e = Entry.find(params[:id])
      out << v.generate({ "id" => e.id, "title" => e.title, "done" => e.done }, purpose: :peek) << v.generate([ e.id, e.title, nil ]) << v.generate(e.title, purpose: "word")
      out << v.generate({ "id" => e.id }, expires_in: 5.minutes).size.to_s << v.generate(e.id, expires_in: 1.hour, purpose: :peek).size.to_s << v.generate("<b> & \u00e9 #{params[:text]}", purpose: :peek)
      out << { "t" => "<b> & \u2029 #{params[:text]}" }.to_json
      out
    end

    # notes about an entry or a tally: what each is about, read one by one and all at once
    def owners_told
      out = []
      e = Entry.find(params[:id])
      t = Tally.find(params[:tally])
      a = Note.create!(body: "on an entry", entry: e, about: e)
      b = Note.create!(body: "on a tally", entry: e, about: t)
      c = Note.create!(body: "on nothing", entry: e)
      out << a.about.class.name << b.about.class.name << c.about.nil?.to_s << a.about.equal?(e).to_s
      fresh = Note.find(a.id)
      first = fresh.about
      out << first.class.name << first&.id.to_s << fresh.about.equal?(first).to_s << first.equal?(e).to_s
      fresh.about_id = params[:other].to_i
      out << fresh.about&.id.to_s << fresh.about.equal?(first).to_s
      fresh.about_type = "Tally"
      fresh.about_id = t.id
      out << fresh.about.class.name << fresh.about&.id.to_s
      fresh.about_type = ""
      out << fresh.about.nil?.to_s
      fresh.about = nil
      out << fresh.about.nil?.to_s << fresh.about_type.inspect
      # asked by what a note is about: an entry or a tally, known only now; nothing; and a record not yet saved
      one = params[:other].to_i > 9 ? t : e
      maybe = params[:other].to_i > 9 ? nil : Note.find(b.id).about
      out << Note.where(about: one).count.to_s << Note.where(about: nil).where(entry: e).count.to_s << Note.where(about: maybe).where("id >= ?", a.id).pluck(:body).sort.join("|")
      out << Note.where(about: Entry.where(id: [ e.id, params[:other].to_i ]).order(:id).to_a).count.to_s
      all = Note.where(entry: e).where("id >= ?", a.id).order(:id).includes(:about)
      out << all.map { |x| x.about ? "#{x.about_type}:#{x.about.id}:#{x.about.class.name}" : "-" }.join(",")
      Note.create!(body: "also", entry: e, about: e)
      twice = Note.where(entry: e, about_type: "Entry").where("id >= ?", a.id).order(:id).preload(:about).to_a
      out << twice.size.to_s << twice.map { |x| x.about&.id.to_s }.join("+") << twice.first.about.equal?(twice.last.about).to_s
      apart = Note.where(entry: e, about_type: "Entry").where("id >= ?", a.id).order(:id).to_a
      out << apart.first.about.equal?(apart.last.about).to_s << apart.first.about.equal?(apart.first.about).to_s
      out << e.remarks.count.to_s << t.remarks.order(:id).map(&:body).join("|") << Note.where(about: e).count.to_s
      Note.where(entry: e).where("id >= ?", a.id).destroy_all
      out
    end

    # values the app itself puts among what the request sent and let through
    def put_told
      out = []
      given = params.fetch(:entry, {}).permit(:title, :ratio)
      given[:title] = "Put #{given[:title]}"
      given[:code] = "PT"
      given[:amount] = params[:n].to_i if params[:n]
      given["terms"] = "1"
      out << given[:title].to_s << given.key?(:code).to_s << given[:code].to_s << given.key?(:amount).to_s << given[:amount].to_s << given.permitted?.to_s << given.key?(:ratio).to_s
      e = Entry.new(given)
      out << e.title.to_s << e.code.to_s << e.amount.inspect << e.terms.to_s << e.save.to_s << e.errors.full_messages.join(",")
      given[:kind] = params[:kind].to_i if params[:kind]
      f = Entry.new(given.merge(slug: "put-#{params[:n]}", amount: 3))
      out << f.kind.to_s << f.amount.inspect << f.save.to_s << given[:amount].to_s
      given[:amount] = nil
      given[:title] = nil
      out << Entry.new(given).amount.inspect << given.key?(:amount).to_s << given[:title].inspect << given.merge(amount: 4)[:amount].to_s << (given.merge(amount: 4)[:amount] == 4).to_s
      out
    end

    # a column read by its name, and what nil answers when it is asked for a hash or a list
    def named_told
      out = []
      e = Entry.find(params[:id])
      out << e[:title].to_s << e["slug"].to_s << e.read_attribute(:code).to_s << e[:amount].inspect << e.shown(params[:short] == "1").to_s << e.shown(false).to_s
      *early, last = e.title.to_s.split
      first, *middle, before, final = params[:text].to_s.split
      out << early.join("+") << last.to_s << first.to_s << middle.join("+") << before.to_s << final.to_s
      rows = params[:text].to_s.split.map { |w| w.chars }
      out << rows.map { |first, *, last| "#{first}#{last}" }.join(",") << rows.select { |_, second, *rest, last| rest.size > 0 && second != last }.size.to_s << rows.map { |*most, last| "#{most.size}#{last}" }.join(",")
      day = Date.new(2026, 3, 1)
      stamp = (e.created_at if params[:short])
      out << (day + 36.hours).iso8601 << (day - 90.minutes).iso8601 << Date.new(2026).to_s << Date.new(2026, 7).to_s << (stamp.to_f > 0).to_s << stamp.to_f.to_i.zero?.to_s
      span = LedgerController::SPANS[params[:short] == "1" ? "day" : "week"]
      out << (span ? (Date.new(2026, 3, 10) - span).to_s : "none") << (Date.new(2026, 3, 10) >= Date.new(2026, 3, 12) - LedgerController::SPANS.fetch("week")).to_s
      with = params[:short] ? LedgerController::WITH : { note: :tally }
      out << Entry.where(id: e.id).includes(with).map { |x| "#{x.user&.name}#{x.note&.body}" }.join("/")
      few = (Set.new([ e.title.to_s ]) if params[:short])
      all = Set.new([ e.title.to_s, "x" ])
      out << (few ? all.intersect?(few).to_s + all.superset?(few).to_s : "no few") << Entry.where(id: Entry.where(id: e.id).reselect(:id)).count.to_s
      by_size = params[:text].to_s.split.each_with_object({}) { |w, by| by[w.size] ||= w }
      out << by_size.except(*Set.new([ 1, 3 ])).map { |k, w| "#{k}#{w}" }.join(",") << by_size.except(*rows.map(&:size).select(&:even?)).keys.join("+") << by_size.except(*[].to_set).size.to_s
      found = by_size.select { |k, _| k > 1 }
      found.reverse_merge!(rows.to_h { |r| [ r.size, r.first.to_s ] })
      out << found.map { |k, w| "#{k}#{w}" }.join(",") << by_size.reverse_merge(0 => "none", 1 => "one").map { |k, w| "#{k}#{w}" }.join(",") << by_size.size.to_s
      out << [ 90.minutes, 2.hours ].min.to_i.to_s << [ LedgerController::SPANS.fetch("day"), 3.days ].max.to_i.to_s
      out << (1..3).flat_map { |i| [ i, i * 10 ] }.join("+") << 90.minutes.positive?.to_s << 0.seconds.zero?.to_s << 90.minutes.to_f.to_s << ((e.updated_at - e.created_at).to_f >= 0).to_s << Entry.includes(nil).where(id: e.id).count.to_s
      out << Current.length_of("abc").to_s << Current.length_of(e.title.to_s).to_s << Current.length_of("abc").to_s << Current.lengths.size.to_s
      out << kept_words.size.to_s
      out << marks(class: "x").keys.join("+") << marks(data: { a: "b" }, class: "y").map { |k, v| "#{k}=#{v}" }.join("+") << nil.to_a.size.to_s << nil.to_h.size.to_s
      out
    end
    def round_line(round)
      all = round.articles
      later = all.where("articles.id > 2").order(id: :desc).map(&:id)
      "#{round.name}: #{all.map(&:id).join(",")} (#{all.size}, #{all.count}, #{all.any?}, #{all.first&.id}, #{all.last&.id}, #{all.to_a.size}) #{later.join(",")} #{round.articles.map(&:title).first}"
    end
    def kept_words
      return [] unless params[:kept]
      Rails.cache.fetch("kept-words-#{params[:id]}") { params[:kept].to_s.split }
    end
    def marks(**options) = { **options[:data].to_h, club: "1" }

    # a hash out of JSON, sifted, and put back into what it came from
    def sifted_told
      out = []
      whole = JSON.parse(params[:json].to_s)
      parts = whole["parts"] || {}
      kept = case params[:keep]
      when "short" then parts.reject { |k, _| k.size > 2 }
      when "none" then parts.reject { |_, _| true }
      else parts
      end
      out << JSON.generate(whole.merge("parts" => kept)) << kept.size.to_s
      out << JSON.generate(whole) << JSON.generate(whole["none"])
      dated = whole.merge("on" => Date.new(2026, 1, 2), "open" => kept.size > 1)
      out << JSON.generate(dated) << dated["on"].to_s
      keys = [ kept.size, params[:keep], :parts, kept.size > 1, 1.5 ]
      out << Rails.cache.fetch(keys) { "kept for #{keys.size}" } << Rails.cache.fetch([ "sifted", whole.keys ]) { whole.keys.join("+") } << Rails.cache.fetch(2.25) { "a number" }
      maybe = (whole.keys if params[:keep])
      out << Rails.cache.fetch([ "sifted keys", maybe, kept.size ]) { "with #{maybe.to_a.size}" }
      out
    end

    # whether a hash, a set and a list filled as the request goes hold anything
    def empties_told
      out = []
      words = params[:text].to_s.split
      sizes = {}
      words.each { |w| sizes[w] = w.size }
      seen = Set.new
      words.each { |w| seen << w.downcase }
      counts = Hash.new(0)
      words.each { |w| counts[w] += 1 }
      out << sizes.blank?.to_s << sizes.present?.to_s << (sizes.presence ? "some" : "none") << sizes.empty?.to_s
      out << seen.blank?.to_s << seen.present?.to_s << (seen.presence ? "some" : "none") << seen.empty?.to_s
      out << counts.blank?.to_s << counts.present?.to_s << words.blank?.to_s << words.presence.to_a.size.to_s << (sizes.presence || { "none" => 0 }).keys.join("+")
      out
    end

    # a file attached to an entry: whether it is there, what it is, and the addresses of it and of a smaller picture
    def files_told
      out = []
      e = Entry.find(params[:id])
      out << e.receipt.attached?.to_s << e.receipt.variable?.inspect << e.receipt.content_type.to_s << e.receipt.byte_size.to_s
      if e.receipt.attached?
        out << url_for(e.receipt) << rails_blob_path(e.receipt) << rails_storage_proxy_path(e.receipt) << rails_storage_redirect_url(e.receipt) << polymorphic_path(e.receipt)
        out << rails_storage_redirect_path(e.receipt, only_path: true) << rails_storage_proxy_path(e.receipt, only_path: false)
      end
      if e.receipt.attached? && e.receipt.variable?
        small = e.receipt.variant(:thumb)
        out << url_for(small) << rails_representation_path(small) << rails_storage_proxy_url(small) << polymorphic_url(small) << rails_storage_redirect_path(small, only_path: true)
        out << rails_representation_url(e.receipt.variant(resize_to_fill: [ 40, 40 ], format: :webp)) << rails_storage_redirect_path(e.receipt.variant(rotate: 90))
      end
      picture = e.receipt.attached? && e.receipt.variable? ? e.receipt.variant(:thumb) : nil
      out << (picture.nil? ? "none" : rails_representation_path(picture)) << helpers.receipt_src(e).to_s << helpers.picture_src(e).to_s
      # The key a file is kept under is made anew for each file: whether it is there, and how long it is.
      nobody = Entry.where(id: params[:nobody]).first
      out << e.receipt.blob&.key.to_s.size.to_s << e.receipt.key.nil?.to_s << e.receipt.blob.nil?.to_s << nobody&.receipt&.blob&.key.nil?.to_s
      out
    end

    # a list of several kinds of thing, each asked the same
    def mixed_told
      out = []
      e = Entry.find(params[:id])
      both = [ Date.new(2026, 1, 2), e.created_at ]
      out << both.map(&:to_s).join(" | ") << both.map { |x| x.to_s }.join(" | ") << both.map { |x| "<#{x}>" }.join << "#{both.first} #{both.last}"
      out << "#{e.created_at}/#{e.day}/#{e.updated_at}" << "day #{e.day} at #{e.created_at}." << [ e.day, e.created_at, nil ].map { |x| "(#{x})" }.join << [ e.created_at, e.created_at ].map(&:to_s).join("=")
      more = [ e.id, e.title, :sym, nil, 1.5, true, Date.new(1999, 12, 31) ]
      out << more.map(&:to_s).join("|") << more.map { |x| "[#{x}]" }.join << more.compact.map { |x| x.class.name }.join(",")
      out
    end

    # what is told to a record from outside, a number in its shapes, and the request's own name
    def inner_told
      out = []
      t = Tally.find(params[:tally])
      out << t.instance_variable_defined?(:@hint).to_s << t.hint
      t.instance_variable_set(:@hint, "set #{t.key}")
      out << t.hint << t.instance_variable_get(:@hint).to_s << t.instance_variable_defined?(:@hint).to_s
      out << helpers.shaped(params[:n].to_f)
      price = Entry.new(price: params[:n].to_s).price
      out << (price ? helpers.priced(price) : "no price")
      out << (price == 3).to_s << helpers.weighed([ price, Entry.new(price: "3").price, Entry.new(price: "-3.25").price, Entry.new(price: "10").price, Entry.new(price: "0").price, Entry.new(price: "9.99").price, Entry.new(price: "-12").price ].compact, params[:n].to_i)
      out << request.request_id.size.to_s << (request.request_id == request.uuid).to_s << (params[:show] ? request.request_id : "-")
      out
    end

    # the SQL of one query put into another: entries that have a stamp so labelled, or a note
    # SQL made of queries and squished, a column under another's name in a UNION, and a condition on no records at all
    # Rows written past the model, several in one statement: counted up where the key is there already (the index by
    # its name says which row that is), skipped, or written; the times are the database's own.
    ADD_UP = "count = tallies.count + EXCLUDED.count, updated_at = EXCLUDED.updated_at"
    def counted_told
      key = params[:key].presence || "seen"
      Tally.upsert_all([ { key: key, count: 2 } ], unique_by: :index_tallies_on_key, on_duplicate: Arel.sql(ADD_UP))
      Tally.upsert({ key: "#{key}-b", count: 5, note: "b" }, unique_by: :key, on_duplicate: :skip)
      Tally.insert_all([ { key: "#{key}-c", count: 1 }, { count: 7, key: "#{key}-d" } ])
      Tally.insert({ key: key, count: 100 }, unique_by: :index_tallies_on_key)
      # The same question asked again is answered from what was said before, until something is written.
      before = [ Tally.where(key: key).pick(:count), Tally.where(key: key).pick(:count), Tally.where(key: key).count ]
      Tally.where(key: key).update_all("count = count + 1")
      after = [ Tally.where(key: key).pick(:count), Tally.where(key: key).count, Tally.find_by(key: key)&.count, Tally.find_by(key: key)&.count ]
      Tally.upsert({ key: key, count: 1 }, unique_by: :key, on_duplicate: Arel.sql(ADD_UP))
      asked = "#{before.join(",")} #{after.join(",")} #{Tally.where(key: key).pick(:count)}"
      Tally.where("key LIKE ?", "#{key}%").order(:key).map { |t| "#{t.key}=#{t.count} #{t.note.inspect} #{t.created_at.present?} #{t.updated_at >= t.created_at}" } << asked
    end
    # Calls on an object of a gem that a constant holds: made by the app's own Ruby, each once. What one gives is
    # read, an error one raises is the app's to rescue by its class, and what was written before stays written.
    def side_told
      out = []
      key = "k#{params[:n].to_i}"
      Tally.bump("side") if params[:bump]
      begin
        was = SIDE_STORE.read(key)
        SIDE_STORE.write(key, "#{was}+#{params[:word]}")
        out << "after #{was.inspect}: #{SIDE_STORE.read(key)}"
        out << SIDE_STORE.exist?(key).inspect << SIDE_STORE.read_multi(key, "none").to_json
        SIDE_STORE.delete if params[:wrong]
        out << "done"
      rescue ArgumentError => e
        out << "#{e.class}: #{e.message}"
      rescue StandardError => e
        out << "another: #{e.class}"
      end
      out << Tally.where(key: "side").pick(:count).inspect
      out
    end
    # A column that keeps JSON as the text it was given (PostgreSQL's json): the text as Rails writes it, read back
    # letter for letter.
    # Rounds written with a state: the word as it came, a word chosen, and none.
    def stated_told
      word = params[:word]
      came = Round.create!(name: "stated #{word}", state: word)
      chosen = Round.create!(name: "chosen #{word}", state: word.presence_in(%w[open shut]))
      came.update!(state: :shut)
      chosen.state = word
      chosen.save!
      [ "#{came.state} #{chosen.state.inspect}", *Round.where("name LIKE ?", "%ed #{word}").order(:id).map { |r| "#{r.name}: #{r.state.inspect}" } ]
    end
    # A record's changes come in the order of its columns, whatever was touched first: read whole and changed,
    # saved, saved a second time, and a new one.
    def changed_told
      r = Round.find(params[:id])
      r.state = r.open? ? "shut" : "open"
      r.name = "changed #{params[:label]}"
      out = [ r.changes.keys.join(","), r.changes.to_json ]
      r.save!
      out << r.saved_changes.keys.join(",") << r.saved_changes.to_json
      made = Round.create!(name: "made #{params[:label]}", state: "shut")
      out << made.saved_changes.keys.join(",") << made.saved_changes.to_json
    end

    # Saved a second time in one request, Rails' clock has moved on and updated_at is among the changes: Rails' to write.
    def changed_twice_told
      e = Entry.find(params[:id])
      e.update!(amount: 11, title: "Once #{params[:label]}")
      e.update!(amount: 10, title: "Twice #{params[:label]}")
      [ e.saved_changes.keys.join(","), e.saved_changes.to_json ]
    end

    # Read by a narrower select, the changes come in the select's own order: Rails' to write.
    def narrowed_told
      r = Round.select(:state, :name, :id).find(params[:id])
      r.name = "narrowed"
      r.state = "shut"
      [ r.changes.keys.join(","), r.changes.to_json ]
    end

    # What an app logs of a request after it: the parameters as the request filters them, passed through a method of
    # the controller's own that copies them and replaces what cannot be written out, and the record's changes through
    # the same filter.
    def logged_told
      r = Round.find(params[:id])
      r.update!(name: "logged #{params[:label]}", state: r.open? ? "shut" : "open")
      kept = request.get? ? {} : kept_params(request.filtered_parameters.except("controller", "action"))
      data = { at: "#{controller_name}##{action_name}", params: kept, changes_made: request.parameter_filter.filter(r.saved_changes).presence }
      none = Round.find(params[:id])
      [ data.to_json, request.parameter_filter.filter(none.saved_changes).presence.to_json, { changes_made: request.parameter_filter.filter(none.saved_changes).presence }.to_json ]
    end

    # A column the filter masks: the word, not the values.
    def logged_user_told
      u = User.find(params[:id])
      was = u.email_address
      u.update!(email_address: "logged-#{params[:label]}@club.test")
      said = request.parameter_filter.filter(u.saved_changes).to_json
      u.update!(email_address: was)
      [ said, kept_params(request.filtered_parameters).to_json ]
    end

    def kept_params(given)
      return nil if given.nil?

      kept = given.deep_dup
      kept.each do |key, value|
        if value.is_a?(ActionDispatch::Http::UploadedFile) || value.is_a?(ActiveStorage::Attached)
          kept[key] = "#{value.class.name} (left out)"
        elsif value.is_a?(Hash)
          kept[key] = kept_params(value)
        elsif value.is_a?(Array)
          kept[key] = value.map { |v| v.is_a?(Hash) ? kept_params(v) : v }
        end
      end
      kept
    end

    def marked_told
      word = params[:word].to_s
      made = Round.create!(name: "marked #{word}", marks: { "word" => word, "size" => word.size, "more" => [ true, nil, "<b> & \"q\" é" ], "none" => {} })
      bare = Round.create!(name: "bare #{word}", marks: {})
      none = Round.create!(name: "none #{word}")
      out = [ "#{made.name} #{bare.name} #{none.name}" ]
      Round.connection.select_rows("SELECT name, marks::text FROM rounds WHERE id > 4 ORDER BY id").each { |name, text| out << "#{name}: #{text.nil? ? "no text" : text}" }
      out
    end
    Outcome = Struct.new(:done?, :note, keyword_init: true)
    def outcome_of(n) = n > 2 ? Outcome.new(done?: true, note: "past two") : Outcome.new(done?: false)
    def asked_told
      out = []
      # a constant that holds an object of a gem: only whether it holds anything is known here
      out << "#{SIDE_LOG.nil?} #{SIDE_LOG.present?} #{SIDE_LOG.blank?}"
      out << (SIDE_LOG.nil? ? "no side log" : "a side log")
      out << "#{request.present?} #{request.blank?}"
      # what an engine of a gem says of itself
      out << "#{Turbo::Engine.engine_name} #{Propshaft::Railtie.railtie_name} #{Turbo::Engine.isolated?}"
      # SQL put together on the way, and as many numbers as it has places
      parts = [ "SELECT entry_id FROM stamps WHERE weight = ?" ]
      nums = [ 1 ]
      if params[:label].present?
        parts << "SELECT id FROM entries WHERE id < ?"
        nums << params[:label].to_s.size
      end
      out << Entry.where(Entry.sanitize_sql_array([ "entries.id IN (#{parts.join(" UNION ")})", *nums ])).order(:id).pluck(:id).join("+")
      # the next such day of the week after a day, and the last before it
      day = Date.new(2026, 12, 28) + params[:label].to_s.size
      out << "#{day} #{day.next_occurring(:monday)} #{day.next_occurring(:sunday)} #{day.prev_occurring(:monday)} #{day.prev_occurring(:saturday)} #{(day.next_occurring(:friday) - day).to_i}"
      # the day of the week asked of a date, and Ruby's own time at a distance from UTC that is written out: a moment
      last = (25..31).find { |d| Date.new(day.year, 3, d).sunday? }
      start = Time.new(day.year, 3, last, 1, 0, 0, "+00:00")
      out << "#{day.sunday?} #{day.monday?} #{day.saturday?} #{last} #{Time.current >= start} #{Time.current.utc < Time.new(2030, 1, day.day, 12, 30, 5, "-05:30")} #{Time.new(2026, 12, day.day, 0, 0, 0, "+02:00").to_i} #{Time.new(2026, 2, nil, nil, 7, nil, "UTC").to_i} #{(Time.current.utc >= start && Time.current.utc < Time.new(day.year + 9, 10, last, 1, 0, 0, "+00:00") ? 1.hour : 0.hours).to_i} #{Time.zone.local(2026, 3, 1) - Time.new(2026, 2, 28, 23, 0, 0, "-01:00")}"
      # OpenSSL's digest of a text
      out << "#{OpenSSL::Digest::SHA256.hexdigest("a #{params[:label]}")} #{OpenSSL::Digest::SHA256.base64digest(params[:label].to_s)}"
      # a variable asked for by a name that is put together from what is known here
      @asked = "so #{params[:label].to_s.size}"
      out << "#{instance_variable_get("@asked")} #{instance_variable_get("@#{controller_name.singularize}").inspect} #{instance_variable_get("@#{action_name}ed").inspect}"
      # the same asked by a concern that other controllers have too
      @ledger, @act_of_ledger = "the book", 7
      out << "#{named_record.inspect} #{named_by_action.inspect}"
      out << [ 1, 3 ].map { |n| o = outcome_of(n); "#{o.done?} #{o.note.inspect}" }.join(" ")
      labelled = Stamp.where(label: params[:label].to_s).select(:entry_id).to_sql
      out << Entry.where(<<~SQL.squish).order(:id).pluck(:id).join("+")
        entries.id   <  3
        OR   entries.id IN (
          #{labelled}
        )
      SQL
      named = [ Stamp.where(weight: 1).select("stamps.entry_id AS id").to_sql, Entry.where(done: true).where("id < ?", 4).select(:id).to_sql ]
      narrow = Entry.from("(#{named.join(' UNION ')}) AS entries")
      out << narrow.select(:id).order(:id).pluck(:id).join("/")
      # kept under a key with the digest of a query's SQL in it; and what to read beforehand, chosen only now
      some = Entry.where(id: [ 3, params[:id].to_i ])
      out << Rails.cache.fetch([ "ledger/asked/v1", Digest::SHA256.hexdigest(some.to_sql), params[:label].to_s ], expires_in: 1.minute) { some.count }.to_s
      beside = params[:id].to_i > 3 ? [ :stamps, :remarks ] : [ :stamps ]
      out << Entry.where(id: [ 3, 4 ]).order(:id).includes(*beside).map { |e| "#{e.stamps.size}n#{e.remarks.size}" }.join(",")
      # a list in written SQL: one mark for each, NULL for an empty one
      words = params[:label].to_s.split(" ").map { _1.downcase }
      out << Entry.where("LOWER(title) IN (?) OR id = ?", words, params[:id].to_i).order(:id).pluck(:id).join("_") << Entry.where("id IN (?)", Entry.where(done: true).limit(2).order(:id).pluck(:id)).count.to_s
      # what each of several records has, gone through as one list and asked by a method of its own
      heavy = Entry.where(id: [ 3, 4, 8, 9 ]).order(:id).to_a.reject(&:done?).flat_map(&:stamps).select(&:heavy?)
      out << heavy.map(&:id).sort.join("h")
      # a narrow, ordered query made a plain one again
      narrowed = Entry.where(done: true).order(:title).select(:id)
      out << narrowed.unscope(:order, :select).count.to_s << narrowed.unscope(:select).limit(2).pluck(:title).join("~") << Entry.where(id: narrowed.unscope(:select).select(:id)).count.to_s
      # ranges of whole numbers picked by what is asked: out of pairs, out of a hash, one or several or none
      sizes = { "small" => [ "Small", 0...20 ], "middling" => [ "Middling", 20..99 ], "large" => [ "Large", 100.. ] }
      spans = params[:label].to_s.split(" ").filter_map { sizes[_1]&.last }
      out << Entry.where(amount: spans).order(:id).pluck(:id).join("r") << spans.count { _1.cover?(params[:id].to_i) }.to_s
      edge = params[:id].to_i > 100 ? [ "none" ] : params[:id].to_i % 5 + 2
      ages = { "low" => ..(edge.is_a?(Array) ? 3 : edge + 1) }.merge({ "high" => 8..9 })
      top = [ params[:id].to_i % 5 + 3, [ "none" ] ][0]
      out << Entry.where(id: ..top).count.to_s
      span = ages[params[:label].to_s.split(" ").first.to_s]
      out << (span ? Entry.where(id: span).count.to_s : "no span") << Entry.where.not(amount: spans).count.to_s
      # an element of a list whose elements may be nil: one that is there, one that is nil, one past the end
      slugs = Entry.where(id: [ 3, 4, 8, 9 ]).order(:id).pluck(:slug)
      out << [ 0, 1, 2, 3, 7, -1 ].map { |i| slugs[params[:id].to_i % 2 + i] || "none" }.join("e")
      # rows of several kinds counted into a hash of hashes that starts empty: under a name, by a value of any kind
      names = %w[kind title amount]
      seen = Entry.order(:id).limit(6).pluck(:kind, :title, :amount, :id, :id)
      tallies = seen.each_with_object(names.index_with { {} }) do |(*values, mask, n), tally|
        next if mask == 9
        index = names.size - 1 - Math.log2(1 + mask % 4).round
        tally[names[index]][values[index]] = n unless values[index].nil?
      end
      out << names.map { |name| "#{name}=#{tallies[name].map { |value, n| "#{value}>#{n}" }.join(",")}" }.join(";")
      out << Entry.where(id: tallies["amount"].keys).count.to_s << Entry.where.not(id: tallies["amount"].keys).count.to_s
      # lists made by name, each by a block of its own; only those asked for, in the order they are asked for
      low = params[:id].to_i
      makers = {
        "few" => -> { Entry.where("id < ?", low).order(:id).limit(2).map { |e| { value: e.id.to_s, label: e.title, count: 1 } } },
        "done" => -> { [ { value: "done", label: "Done", count: Entry.where(done: true).count } ] },
        "none" => -> { [] }
      }
      only = params[:label].to_s.split(" ").presence
      made = makers.slice(*(only || makers.keys)).transform_values(&:call)
      out << made.map { |name, list| "#{name}:#{list.map { |f| "#{f[:value]}=#{f[:label]}=#{f[:count]}" }.join("|")}" }.join(";")
      # columns chosen by what the schema has
      out << LedgerFacts.rows.join(",") << LedgerFacts.slugged?.to_s << LedgerFacts.shelved?.to_s
      # a range gone through for the first place that fits, with its end in or out, and none where nothing fits
      marks = params[:label].to_s.split(" ")
      from = params[:id].to_i % 2
      out << (from...marks.size).find { |j| marks[j].size > 3 }.inspect << (from..marks.size).select { |j| j.even? }.join << (0...marks.size).count { |j| marks[j] == "low" }.to_s << (3...from).find { |j| j > 0 }.inspect
      # a written piece for each word asked, and a value for each; none asked is no condition
      parts = params[:label].to_s.split(" ").grep(/\A[a-z]+\z/)
      out << Entry.where(parts.map { "LOWER(entries.title) LIKE ?" }.join(" OR "), *parts.map { |w| "%#{Entry.sanitize_sql_like(w)}%" }).count.to_s
      # a word made plain for a pattern, and a value by its name in written SQL, twice
      word = params[:label].to_s
      out << Regexp.escape(word) << Regexp.escape("\t a.b*c-#{word}~\n")
      out << Entry.where(Entry.sanitize_sql_array([ "LOWER(title) = :w OR title = :w OR CAST(id AS TEXT) = :n", w: word, n: params[:id].to_s ])).count.to_s
      # the rows of written SQL that only reads, with a query's own SQL in it
      stamped = Entry.where("id < ?", 20).select(:id).to_sql
      counted = Stamp.connection.select_rows(<<~SQL.squish).map { |id, n| [ id.to_i, n.to_i ] }
        WITH picked AS (#{stamped})
        SELECT stamps.entry_id, COUNT(*)
        FROM picked
        JOIN stamps ON stamps.entry_id = picked.id
        GROUP BY stamps.entry_id
        ORDER BY COUNT(*) DESC, stamps.entry_id ASC
        LIMIT #{3}
      SQL
      out << counted.map { |id, n| "#{id}x#{n}" }.join("&")
      # groups of rows, each with a name or none: made in one place with a name, added to in another without
      slugs_by_id = Entry.where(id: [ 3, 4 ]).pluck(:id, :slug).to_h
      sorted = Entry.order(:id).limit(6).pluck(:id, :title, :kind).group_by(&:last).map { |_kind, members| [ members, slugs_by_id[members.first.first] ] }
      sorted << [ Entry.where(id: 9).pluck(:id, :title, :kind), nil ]
      out << sorted.map do |members, name|
        name ||= members.map { |r| r[1] }.min_by(&:length)
        "#{name.to_s.parameterize}:#{members.map(&:first).join("+")}"
      end.join(" ")
      # a time zone is no text
      out << Time.zone.is_a?(String).to_s << Time.zone.is_a?(ActiveSupport::TimeZone).to_s
      # pairs whose key may be nil, made a hash without them
      out << Entry.where(id: [ 3, 4, 9 ]).order(:id).to_h { |e| [ e.slug, e.id ] }.except(nil).map { |slug, id| "#{slug}:#{id}" }.join(";")
      # nil, one title or several, known only when asked
      titles = params[:label] == "PT" ? nil : params[:id].to_i > 3 ? Entry.where(id: [ 3, params[:id].to_i ]).pluck(:title) : Entry.find(3).title
      out << Entry.where(title: titles).order(:id).pluck(:id).join("=")
      out << Note.where(about: Entry.where(id: 0).to_a).count.to_s << Note.where(about: Entry.where(id: params[:id].to_i).to_a).count.to_s
      out
    end

    def sql_told
      out = []
      made = Stamp.create!(entry: Entry.find(params[:id]), label: params[:label].presence || "none", weight: 3)
      stamped = Stamp.where("stamps.entry_id = entries.id").where(label: params[:label].to_s).select(1).to_sql
      noted = Note.where("notes.entry_id = entries.id").where(entry_id: [ params[:id].to_i, 4 ]).where(tally_id: nil).select(1).to_sql
      either = [ stamped, noted ].map { "EXISTS (#{_1})" }.join(" OR ")
      out << Entry.where(either).order(:id).pluck(:id).join(",") << Entry.where("EXISTS (#{stamped})").count.to_s << Entry.where("NOT EXISTS (#{noted})").where(done: true).count.to_s
      done = Entry.where(done: true, kind: :transfer).where("id > ?", 0).order(:id).limit(2).select(:id).to_sql
      heavy = Stamp.where(weight: 3, entry_id: params[:id].to_i).distinct.select(:entry_id).to_sql
      out << Entry.where("id IN (#{heavy})").pluck(:id).join("+")
      first = Entry.where(done: true).where("id < ?", 5)
      more = Entry.where(id: Stamp.where(weight: 3).reselect(:entry_id))
      both = Entry.from("(#{first.to_sql} UNION #{more.to_sql}) AS entries").order(:kind, :id)
      out << both.to_a.map { |x| "#{x.id}#{x.kind[0]}" }.join(",") << both.where(done: false).count.to_s << both.limit(1).pluck(:title).join
      out << Stamp.group(:entry_id).pluck(:entry_id, Arel.sql("SUM(CASE WHEN weight > 2 THEN weight ELSE 0 END)")).map { |id, sum| "#{id}:#{sum.to_i}:#{sum.to_f > 2}" }.sort.join(",")
      out << Entry.where(id: params[:id]).pluck(Arel.sql("SUM(amount * 3)")).map { |x| x.nil? ? "none" : x.to_i.to_s }.join << Entry.where(id: 0).pluck(Arel.sql("SUM(amount)")).compact.size.to_s
      out << Entry.where(id: params[:id]).pluck(Arel.sql("EXTRACT(EPOCH FROM updated_at - created_at)")).compact.map(&:to_f).map { |x| x >= 0 }.join if params[:clock]
      labelled = Stamp.where(label: params[:label].to_s).select(:entry_id).to_sql
      wide = Entry.where(<<~SQL.squish)
        entries.id   <  3
        OR   entries.id IN (
          #{labelled}
        )
      SQL
      out << wide.order(:id).pluck(:id).join("+")
      named = [ Stamp.where(weight: 3).select("stamps.entry_id AS id").to_sql, Entry.where(done: true).where("id < ?", 4).select(:id).to_sql ]
      narrow = Entry.from("(#{named.join(' UNION ')}) AS entries")
      out << narrow.select(:id).order(:id).pluck(:id).join("/")
      if params[:lists]
        columns, names = SET_COLUMNS.values, SET_COLUMNS.keys
        sets = Entry.where("id < ?", 20).order(:id).unscope(:order).group(Arel.sql(SETS_SQL)).pluck(*columns.map { |c| Arel.sql(c) }, Arel.sql(SETS_MASK_SQL), Arel.sql("COUNT(*)"))
        out << names.join("+")
        out << sets.map { |kind, done, big, mask, count| "#{kind.nil? ? "-" : kind}#{done.nil? ? "-" : done}#{big || "-"}:#{mask}:#{count}" }.sort.join(" ")
        told = Stamp.where(entry_id: [ params[:id].to_i, 3 ]).pick(Arel.sql("COUNT(*), md5(string_agg(concat_ws(':', id, weight, label), ',' ORDER BY id))"))
        none = Stamp.where(entry_id: 0).pick(Arel.sql("COUNT(*), md5(string_agg(label, ','))"))
        out << "#{told[0]}/#{told[1]}/#{none[0]}/#{none[1].nil?}"
        rows = Entry.left_joins(:stamps).where(id: [ params[:id].to_i, 4, 9 ]).group(:id).order(:id).pluck(:id, Arel.sql("array_agg(DISTINCT stamps.label)"))
        out << rows.map { |id, labels| "#{id}:#{Array(labels).map { _1.nil? ? "nil" : _1 }.join("~")}:#{Array(labels).compact.size}" }.join(",")
      end
      # a row written past the model: nothing checked, and one that would break the unique key left out
      now = Time.current
      2.times { |i| Tally.insert({ key: "past-#{params[:id]}", count: 7 + i, note: params[:label].presence, created_at: now, updated_at: now }) }
      past = Tally.find_by(key: "past-#{params[:id]}")
      out << "#{Tally.where(key: "past-#{params[:id]}").count}#{past&.count}#{past&.note}"
      made.destroy
      out << Entry.where("id IN (#{done})").count.to_s << Stamp.where("entry_id IN (#{Entry.where(done: false).select(:id).to_sql})").count.to_s
      out
    end
end
