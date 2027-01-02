# Names and where they live. A name a block or a method gives a value only on some paths holds nothing each time the
# block or the method is gone into again; a name that was there before the block is the one outside, and keeps what it
# holds; `while` and `retry` are no new place for names at all. One way in for each case, so that each stands alone.
class ScopesController < ApplicationController
  before_action { @w = params[:w].to_s; @n = params[:n].to_i }

  def each_block
    out = []
    %w[a b c a].each do |w|
      mark = "!" if w == @w
      out << "#{w}#{mark}"
    end
    render plain: out.join(" ")
  end

  def map_block = render(plain: %w[a b c a].map { |w| up = w.upcase if w == @w; "#{w}#{up.inspect}" }.join(" "))

  def times_block
    out = []
    4.times do |i|
      hit = i * 10 if i == @n
      out << hit.inspect
    end
    render plain: out.join(" ")
  end

  def nested
    out = []
    [ 1, 2 ].each do |i|
      [ 1, 2, 3 ].each do |j|
        inner = "x" if i == 1 && j == @n
        out << "#{i}#{j}#{inner}"
      end
    end
    render plain: out.join(" ")
  end

  # A name of the outer block, written in the inner one: it is the outer block's, new each time the outer goes round.
  def nested_outer
    out = []
    [ 1, 2, 3 ].each do |i|
      seen = nil
      [ 1, 2, 3 ].each { |j| seen = j if j == @n && i == 2 }
      first = i if i == @n
      out << "#{seen.inspect}/#{first.inspect}"
    end
    render plain: out.join(" ")
  end

  def helper_in_loop = render(plain: %w[up down up down].map { |d| word_for(d, @w, sep: ":") }.join(" "))

  def helper_twice = render(plain: "#{word_for("up", @w, sep: "=")}#{word_for("down", @w, sep: "=")}#{word_for("up", "up", sep: "=")}")

  def partial_in_loop
    @words = %w[a b c a]
  end

  def memo = render(plain: %w[a bb a ccc bb].map { |w| kept_word(w) }.join(" "))

  def lambda_twice
    say = ->(w) { mark = "!" if w == @w; "#{w}#{mark}" }
    render plain: [ say.("a"), say.("b"), say.("a"), say.call("c") ].join(" ")
  end

  def or_and_plus
    out = []
    [ 1, 2, 3, 4 ].each do |i|
      total = 10 if i == @n
      total ||= 0
      total += i
      out << total
    end
    render plain: out.join(" ")
  end

  def if_assign
    out = []
    [ 1, 2, 3 ].each do |i|
      if (hit = (i * 2 if i == @n))
        out << "hit #{hit}"
      else
        out << "none #{hit.inspect}"
      end
    end
    render plain: out.join(", ")
  end

  # A range chosen by a test, its ends times: the compiler holds a range as two ends, so this is Rails' to answer.
  def chosen_range
    window = @n.positive? ? (Time.current - @n.days)..(Time.current + @n.days) : Time.current.all_day
    render plain: Seat.where(created_at: window).count.to_s
  end

  # A status that is worked out and may be nil (`status:` alone is the local of that name).
  def worked_status
    status = @n.positive? ? 400 + @n : nil
    render plain: "said #{status.inspect}", status:
  end

  # Code points made into a text: one, two, three and four bytes each, and one that is worked out.
  def packed
    render plain: [ 65 + @n, 233, 9731, 128079 ].pack("U*")
  end

  # gsub and sub with a hash: each thing found is looked up, and what the hash does not name is taken out.
  LEET = { "0" => "o", "1" => "i", "3" => "e", "@" => "a", "!" => "" }.freeze
  def leet = render(plain: "#{@w.gsub(/[0135@!]/, LEET)} #{@w.sub(/[0-9]/, LEET)}")

  # squeeze with nothing named: each run of one character becomes one, letters past ASCII too.
  def squeezed = render(plain: [ @w.squeeze, @w.squeeze(" "), @w.split.map(&:squeeze).join("+"), "#{@w}#{@w}".squeeze ].join("|"))

  # Names given to a method together with ** of a hash: the names are themselves, the hash gives the rest, and what
  # it leaves out is what the method says it is without. A name given both ways is Rails' to answer.
  def names_and_rest
    rest = {}
    rest[:b] = "from the hash" if @n > 0
    rest[:d] = @n * 2 if @n > 1
    rest[:a] = "twice" if @n == 9
    render plain: Nooks.kw_take(a: @w, c: @n, **rest)
  end

  # Integer(text, 10, exception: false): the number a text is in base ten, or nothing.
  def base_ten = render(plain: [ Integer(@w, 10, exception: false), Integer(params[:n].to_s, 10, exception: false) ].inspect)

  # A digest keyed with a key the app's own generator makes of its secret.
  def keyed = render(plain: OpenSSL::HMAC.hexdigest("SHA256", Rails.application.key_generator.generate_key("club/viewer", 32), @w).first(32))

  # The session's token as the action itself gives it (a player sends it with what it posts later).
  def own_token = render(plain: form_authenticity_token)

  # Whether an association is loaded, asked of a record that is of one class or of another.
  def loaded_either
    thing = @n.odd? ? Article.order(:id).first : Entry.order(:id).first
    before = thing.association(:user).loaded?
    thing.user
    render plain: "#{before} #{thing.association(:user).loaded?}"
  end

  # Random letters and digits: what is said of them is only what is the same each time.
  def random_word
    a, b = SecureRandom.alphanumeric(8), SecureRandom.alphanumeric(@n)
    render plain: "#{a.match?(/\A[A-Za-z0-9]{8}\z/)} #{b.size} #{b.match?(/\A[A-Za-z0-9]*\z/)} #{SecureRandom.alphanumeric.size} #{a == SecureRandom.alphanumeric(8)}"
  end

  # demodulize: the last name of a text written like a constant's path.
  def last_name = render(plain: [ @w.demodulize, "#{@w}::Inner::Leaf".demodulize, "A::#{@w}".demodulize, ":#{@w}:".demodulize ].join("|"))

  # A digest of a text that is a plain text on one path and one made safe for a page on the other.
  def digest_either
    id = @n.odd? ? @w : ERB::Util.html_escape(@w)
    render plain: Digest::SHA256.hexdigest(id.to_s).first(16)
  end

  # A thing kept for the request under its class and its number, the thing being of one class or another.
  def kept_by_class
    thing = @n.odd? ? Article.order(:id).first : User.order(:id).first
    @names ||= {}
    key = [ thing.class, thing.id ]
    first = @names.fetch(key) { @names[key] = "#{thing.class.name} #{thing.id}" }
    render plain: "#{first} #{@names.fetch(key) { "not kept" }} #{Rails.cache.object_id == Rails.cache.object_id}"
  end

  # `found || {}` where what is found is a hash with a hash in it, or nothing: merged into an answer.
  def found_or_empty = render(json: { status: "ok", n: @n }.merge(pushed(@n) || {}))

  # A hash matched against patterns: a text written out, one of two, and a text taken by name.
  def matched
    grant = { kind: @w, provider: (@n.odd? ? "dam" : "mux"), provider_id: (@n > 2 ? @n : "id#{@n}"), policy: "signed" }
    found = case grant
            in { kind: "hls", provider: "mux", provider_id: String => id } then id
            in { kind: "mux", policy: "signed", provider_id: String => id } then "signed #{id}"
            in { kind: "hls" | "mp4", provider: "dam", provider_id: String => id } then "dam #{id}"
            else nil
            end
    render plain: found.inspect
  end

  # A thing that is a lambda to be called, or the answer itself: asked which it is.
  def call_or_value
    late = -> { "#{@w} late" }
    render plain: [ resolved(late), resolved(@w), late.respond_to?(:call), late.respond_to?(:upcase) ].join("|")
  end

  # A lambda written here and called from inside an object: it calls a method of this controller.
  def asked_later
    render plain: [ Nooks::Asker.new(ask: -> { shouted(@w) }).answer, Nooks::Asker.new(ask: "plain #{@n}").answer, Nooks::Asker.new(ask: nil).answer.inspect ].join("|")
  end

  # An enum's word in a hash given as JSON: of a record, of one that may not be there, and of several.
  def enum_word
    first = Article.order(:id).first
    none = Article.where(id: -@n).first
    render json: { status: first.status, none: none&.status, kind: Entry.order(:id).first&.kind, all: Article.order(:id).limit(3).map(&:status), n: @n }
  end

  def rescued_name
    out = []
    [ 1, 2, 3 ].each do |i|
      begin
        raise ArgumentError, "bad #{i}" if i == @n
      rescue ArgumentError => err
      end
      out << (err ? err.message : "fine")
    end
    render plain: out.join(", ")
  end

  def case_arm
    out = []
    [ 1, 2, 3 ].each do |i|
      case i
      when @n then word = "hit"
      end
      out << word.inspect
    end
    render plain: out.join(" ")
  end

  # The same begin gone through again is no new place: what was written before the retry is still there.
  def retried
    tries = 0
    said = begin
      kept = "first" if tries == 0
      tries += 1
      raise ArgumentError, "again" if tries <= @n
      "#{kept.inspect} #{tries}"
    rescue ArgumentError
      retry
    end
    render plain: said
  end

  # `while` is no place of its own: a name given a value in one round holds it in the next.
  def while_loop
    out = []
    i = 0
    while i < 4
      held = "set#{i}" if i == @n
      out << held.inspect
      i += 1
    end
    render plain: out.join(" ")
  end

  def until_loop
    out = []
    i = 0
    until i > 3
      held = i if i == @n
      out << held.inspect
      i += 1
    end
    render plain: out.join(" ")
  end

  # `loop do` is a block: each round begins with nothing.
  def loop_block
    out = []
    i = 0
    loop do
      held = "set#{i}" if i == @n
      out << held.inspect
      i += 1
      break if i > 3
    end
    render plain: out.join(" ")
  end

  # A name that was there before the block is the one outside: the block writes it, and it keeps what it was given.
  def outer_name
    last = nil
    kept = "before"
    [ 1, 2, 3, 4 ].each do |i|
      last = i if i == @n
      kept = "round #{i}" if i == @n + 1
    end
    count = 0
    [ 1, 2, 3 ].each { |i| count += i if i >= @n }
    render plain: "#{last.inspect} #{kept} #{count}"
  end

  private
    def shouted(w) = "#{w.upcase}! (#{action_name})"
    def resolved(x) = x.respond_to?(:call) ? x.call : x
    def pushed(n) = n.odd? ? { push: { url: "u#{n}", key: nil } } : nil
    # (given more than it names, so that it is written out where it is called)
    def word_for(direction, pressed, **more)
      look = "hot" if direction == "up" && pressed != "up"
      "#{direction}#{more[:sep]}#{look.inspect}"
    end

    def kept_word(word)
      (@kept_words ||= {})[word] ||= begin
        long = word.upcase if word.size > 1
        "#{word}:#{long.inspect}"
      end
    end
end
