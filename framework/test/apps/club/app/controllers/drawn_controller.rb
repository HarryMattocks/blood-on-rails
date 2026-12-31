# The same few words, drawn in each way a controller can ask for.
class DrawnController < ApplicationController
  include Editioned
  allow_unauthenticated_access
  PARTS = %w[short tall wide].freeze
  SHAPES = [ "%{who} has %{count}", "100%% of %{who}", "nothing asked" ].freeze

  def show
    @title = params[:title].presence || "Drawn"
    case params[:how]
    when "with" then render "drawn/with", locals: { who: params[:who].to_s, article: Article.order(:id).first, loud: true }
    when "bare" then render :with, layout: false, locals: { who: "bare", article: nil, loud: false }
    when "part" then render partial: "drawn/part", locals: { word: params[:who].to_s }
    when "partial_status" then render partial: "part", locals: { word: "gone" }, status: :gone
    when "text" then render "drawn/plain", formats: :text, layout: false
    when "words" then words
    when "walked" then walked
    when "priced"
      price = Phrases::Price.new(amount: params[:n].to_i, **(params[:note] ? { note: params[:note] } : {}))
      sizes = {}
      case params[:kind]
      when "wide" then sizes = { "a" => 3, "b" => 1 }
      when "own" then sizes = { params[:note].to_s => 2 }
      end
      render plain: "#{price.shown} #{Phrases.marks(params[:text], "{Last:one}").map { |k, v| "#{k}=#{v}" }.join(",")} #{sizes.sort_by(&:last).to_h.keys.join("+")} #{helpers.keeps_pages?}"
    when "needless"
      query = request.query_parameters
      left = { "a" => 1, "b" => 2 }.except(*(params[:drop].split(",") if params[:drop]))
      render plain: "#{query.keys.select { |key| needless?(key, query) }.join(",")} #{left.keys.join} #{left == {}} #{left.reject { true } == {}}"
    when "once" then once_each
    when "either" then either
    when "tallied" then tallied
    when "ruled" then ruled
    when "parsed" then parsed
    when "edition" then render plain: "#{edition} #{Edition.for(controller_path)} #{Edition.shared}"
    when "nothings" then nothings
    when "swapped" then render :swapped
    when "sometimes" then sometimes
    when "places" then render plain: [ params[:code], *Places.of(params[:code].to_s).map(&:inspect), Places.all(params[:more]) ].join(" ")
    when "quiet" then render :quiet
    when "phrases" then phrases
    when "modules" then render :modules
    when "remarks" then render plain: Remark.order(:id).limit(8).map { |r| "#{r.latest&.id} #{r.id}:#{r.sample&.author}:#{r.others.count}:#{r.others.order(:id).map(&:id).join("+")}" }.join("\n")
    when "sided"
      word, tone, count = sided(params[:side].to_s)
      render plain: "#{word}/#{tone}/#{count}"
    when "choice" then render plain: Choice.from(cookies, strict: params[:strict].present?).allows?(:figures).to_s
    when "filled" then render plain: filled((params[:n] || 2).to_i).map(&:inspect).join("|")
    when "card" then @article = Article.order(:id).offset(params[:at].to_i).first
      render :card
    else render :show, status: :accepted
    end
  end

  def feed = render(plain: "feed #{params[:id]}")

  private def words
    text, most = params[:text].to_s, (params[:most] || 12).to_i
    lines = [ text.truncate(most, separator: " ", omission: "…"), text.truncate(most, omission: ""), text.truncate(most, separator: "an") ]
    shape = params[:shape].presence || SHAPES[most % 3]
    lines << format(shape, who: text, count: most)
    lines << Article.order(:id).first.stamps.join("+")
    lines << PARTS.select { |part| fits?(part) }.join("+")
    lines << PARTS.reject { |part| fits?(part) }.join("+")
    render plain: lines.join("\n")
  end
  # What stands under what, gone through from the top; a ring in it ends.
  def walked
    articles = Article.order(:id).limit(6).to_a
    under = articles.group_by { |article| article.id / (params[:by] || 2).to_i }
    seen = Set.new
    walk = ->(article) { seen.add?(article.id) ? [ article, *under.fetch(article.id, []).flat_map(&walk) ] : [] }
    down = ->(n) { n <= 0 ? "." : "#{n}#{down.call(n - 1)}" }
    ids = articles.first(2).flat_map(&walk).map(&:id)
    ids += articles.last(1).map(&:id) if params[:last]
    render plain: "#{ids.join(",")} #{down.(ids.size)}"
  end
  def phrases
    digest, text = Phrases.bundle(I18n.locale)
    pair = Phrases::Pair.new(*params[:pair].to_s.split("-"))
    tags = [ Phrases::Tag.new("a"), Phrases::Tag.new("b", params[:pair]) ]
    render plain: [ digest, text, pair.first, pair.last, *tags.map { "#{_1.key}:#{_1.name}" }, CGI.unescape(params[:raw].to_s), helpers.stylesheet_path(params[:sheet] || "application") ].join("\n")
  end
  # A hash with keys that are there on one condition only.
  def sometimes
    extra = params[:extra].present?
    hash = extra ? { a: 1, b: 2, loud: true, tone: "x" } : { a: 1 }
    hash = { z: 0 }.merge(hash)
    more = { first: "f" }
    more[:second] = params[:extra] if extra
    lines = [ hash.size, hash.keys.join(","), hash.map { |k, v| "#{k}=#{v}" }.join(","), hash[:loud].inspect, hash[:b].inspect, hash.key?(:b), hash.any?, hash.empty?, hash.to_a.length ]
    lines += [ more.values.join(","), more.count, more[:second].inspect, more.fetch(:second, "none"), more.transform_values(&:upcase).to_a.flatten.join("-") ]
    found = []
    hash.each { |k, v| found << "#{k}:#{v}" }
    lines << found.join(" ") << hash.to_json << hash.fetch(:b) { 9 }
    lines << helpers.tag.div("t", **(extra ? { hidden: true, id: "i", data: { a: 1 } } : { id: "o" })) << helpers.tag.i(class: [ "a", ("b" if extra) ], **hash)
    render plain: lines.join("\n")
  end
  def ruled
    return render(plain: "open") if HouseRules.open?
    render plain: [ "closed", HouseRules.greet(params[:who].to_s), HouseRules.config.limit, HouseRules.config.named("hall"), HouseRules.config.named(params[:who].to_s).inspect ].join("|")
  end
  # Words sorted into lists that stand in one hash.
  def parsed
    found = { words: [], numbers: [], ids: [] }
    params[:text].to_s.squish.split(" ").each { |word| sort_word(word, found) }
    found[:ids].concat(Article.where(id: found[:numbers].to_set).order(:id).pluck(:id))
    first = Article.find_by(id: params[:none])
    near = Article.where(id: [ first&.id, 2 ]).order(:id).pluck(:id)
    render plain: [ found[:words].join("+"), found[:numbers].sum, found[:ids].uniq.inspect, near.inspect, "[#{params[:text].to_s.squish}]", first&.comments&.to_a.to_a.size ].join(" ")
  end
  KINDS_OF = { "all" => %w[one two], "few" => %w[one] }.freeze
  def tallied
    index = Hash.new { |h, k| h[k] = [] }
    params[:text].to_s.split.each { |word| index[word.parameterize] << word.size }
    bare = index.tap { |h| h.default_proc = nil }
    kinds = params[:kinds].to_s.split(",").flat_map { |k| KINDS_OF.fetch(k, k) }
    render plain: [ index["none"].inspect, bare["none"].inspect, index.size, index.map { |k, v| "#{k}:#{v.sum}" }.join(","), kinds.join("+") ].join(" ")
  end
  # One list, or another whose things may be missing.
  def once_each
    keys = params[:keys].to_s.split(",")
    got = [ KINDS_OF[keys.shift], KINDS_OF.key?(keys.shift), KINDS_OF.fetch(keys.shift || "all"), Places::KNOWN[keys.shift], Places::PLAIN.key?(keys.shift), { "few" => 1, "all" => 2 }[keys.shift] ]
    render plain: "#{got.map(&:inspect).join("|")} #{keys.join("+")}"
  end
  def either
    numbers = params[:n].to_s.split(",").map(&:to_i).presence || Note.order(:id).limit(3).map(&:entry_id)
    kept = Array(params[:n].presence&.split(",")).map(&:to_i)
    kept = kept.presence || [ nil, 4 ]
    chosen = nil
    chosen ||= params[:n] ? [ 1, 2 ] : [ nil ]
    render plain: [ numbers, kept, chosen ].map(&:inspect).join("|")
  end
  def sort_word(word, found)
    if word.match?(/\A\d+\z/) then found[:numbers] << word.to_i
    elsif word.length > 1 then found[:words].concat([ word, word.reverse ]) end
  end
  LENGTHS = { "short" => [ "Short", 0...300 ], "long" => [ "Long", 300.. ] }.freeze
  # What is asked only of things that are there.
  def nothings
    seen = Entry.limit(params[:n].to_i).pluck(:id, :title).to_h if params[:n]
    none = Array(params[:of].presence&.split(",")).filter_map { LENGTHS[_1]&.last }
    more = { "a" => 1, "b" => 2, "c" => 3 }.except(*params[:drop].to_s.split(","))
    kind = case chip
    when nil then "none"
    when "event" then "the event"
    when /\Aplayer-(\d+)\z/ then "player #{$1.to_i + 1}"
    else "other" end
    clean = params[:text].to_s.gsub(/\A[\s\p{P}&&[^(\[]]+|[\s\p{P}&&[^)\].]]+\z/, "")
    render plain: [ seen.to_h.size, none.size, more.to_a.join("-"), kind, "<#{clean}>" ].join("|")
  end
  def chip = params[:chip].presence
  def sided(side)
    case side
    when "a" then [ "first", :plain, 1 ]
    when "b" then [ "second #{side}", nil, side.size ]
    when "c" then raise ActiveRecord::RecordNotFound, "no #{side}"
    else [ "#{side}#{side}", :loud, side.size * 2 ] end
  end
  # Lists and hashes made empty in one place and filled in another.
  def filled(count)
    a, b, c, d, e, f = [], [], {}, Set.new, [ 1 ], []
    fill(a, count)
    fill(b, count) { |n| n * 2 }
    note(c, count)
    see(d, count)
    fill_words(e, count)
    @kept = []
    keep(count)
    g = [ count ]
    [ [ 1, 2 ], [ 3 ] ].each { |pair| pair << count
      f << pair }
    [ a, b, c, d.to_a, e, @kept, g, f, fill([], count), given_again([ 1 ], count) ]
  end
  def fill(list, count) = count.times.each { |n| list << (block_given? ? yield(n) : n) }.then { list }
  def note(hash, n) = hash["n"] = n
  def see(set, count) = count.times { |n| set.add("s#{n % 2}") }
  def fill_words(list, count) = count.times { |n| list.push("w#{n}") }
  def keep(count) = count.times { |n| @kept << n }
  def given_again(list, count)
    list = list.map(&:to_s)
    list << "x" if count > 1
    list
  end
  def fits?(part) = params[:"is_#{part}"].present?
end
