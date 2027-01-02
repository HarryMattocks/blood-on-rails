# Lists put together and taken apart, and a thing kept beside its place: [entry, 1] is a pair whatever the entry is.
class Runs
  READERS = { "word" => :title, "size" => :length_of_title, "none" => :blank_title? }.freeze
  Said = Data.define(:title) do
    def length_of_title = title.length
    def blank_title? = title.blank?
    def sort_key = [ title.length, title ]
  end
  Quiet = Data.define(:title) do
    def sort_key = [ 0, title ]
  end
  Group = Data.define(:name, :members)

  def initialize(words) = @words = words

  def entries = @words.map { |w| w.length > 4 ? Said.new(title: w) : Quiet.new(title: w) }
  def placed = entries.each_with_index.sort_by { |e, i| [ *e.sort_key, i ] }.map(&:first).map(&:title)
  def turned = entries.sort_by.with_index { |e, i| [ e.is_a?(Said) ? 1 : 0, -i ] }.map { _1.sort_key.last }

  # A name that is given for some groups only.
  def groups
    found = @words.group_by(&:length).map { |n, all| [ all, (n > 4 ? "long" : nil) ] }
    found << [ [ "none" ], nil ]
    found.map { |members, name| Group.new(name: name || members.min_by(&:length), members:) }
  end

  def by_name
    name = ->(g) { I18n.transliterate(g.name).downcase }
    groups.sort_by { |g| [ -g.members.size, name.(g) ] }.map { "#{_1.name}:#{_1.members.size}" }
  end

  def sums = @words.each_with_object(Array.new(4, 0)) { |w, out| w.chars.each_with_index { |c, i| out[i] += c.to_i(36) if i < 4 } }
  def flags(n) = Array.new(n, false).each_with_index.map { |f, i| f || i.odd? }

  def told = READERS.to_h { |key, reader| [ key, entries.grep(Said).map(&reader).tally ] }
  def asked(key) = entries.grep(Said).map { |s| s.public_send(READERS[key]) }

  def pushed(more, extra) = @words.first(1).push(*(more if more.present?)).push("and", *extra)
  def runs = @words.slice_before { _1.start_with?("b") }.to_a
  def ends = @words.slice_after { |w| w.length == 3 }.map { |r| r.join("-") }
  def found = @words.lazy.filter_map { |w| w.upcase if w.length > 3 }.first
  def later = @words.lazy.select { |w| w.length > 3 }.map { "#{_1}!" }.first
  def based = @words.map { |w| [ w.to_i, w.to_i(16), w.to_i(2), w.to_i(36), w.length.to_s(2), (w.to_i(36) - 99).to_s(16) ] }
  def kinds_of(given) = given.map { |k, v| "#{k.inspect}=#{v}#{"!" if k == "era"}" }.join(" ")
  def given_words = [ kinds_of("era" => @words.size), kinds_of("era" => 1, old: 2), kinds_of(era: 1), kinds_of({ "era" => 3 }) ]
  # An address inside a text, one there may not be, and several joined.
  def self.address(said) = (IPAddr.new(said) if said.present?)
  def self.told_of(words)
    at = address(words.first)
    kept = words.compact_blank.map { |w| address(w) }
    "from #{at} (#{kept.first}) by #{kept.join(", ")}"
  rescue IPAddr::Error
    "no address"
  end
  # A block that is compiled once for each thing of a written hash, with names given on one path only, in it and in a block inside.
  def unrolled = { "a" => :size, "b" => :upcase, "c" => :reverse }.flat_map { |k, m| x = k if k == "a"; @words.map { |w| y = w if w.size > 3; "#{x.inspect}#{y.inspect}#{w.public_send(m)}" } }
  def self.place(env = ENV) = env["CLUB_PLACE"].to_s.strip.presence || "hall"
  def self.places = [ place, place({ "CLUB_PLACE" => " attic " }) ].join(",")
  # A name that held a text and then a number, written into a column of numbers.
  def self.counted(said)
    word, times = said.split
    times = Integer(times.to_s, exception: false).to_i
    Tally.upsert_all([ { key: word, count: times, note: "run" } ], unique_by: :index_tallies_on_key, on_duplicate: Arel.sql("count = tallies.count + EXCLUDED.count")) if times.positive?
    Tally.where(key: word).pick(:count)
  end
  def self.letters = [ "éclair ÿ ŀ", "Ёлка", "a – b “c” …", "€5", "かな カナ 漢字 한글", "tab\té\"#{"{"}" ]
  def newest(times) = (times.compact.max || Time.at(0)).to_i
end
