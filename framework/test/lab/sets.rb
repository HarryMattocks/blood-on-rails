# Set: nothing twice, in the order put in, against Ruby's own.
require "set"
module Lab
  SMALL = %w[a an and at by].to_set.freeze
  CAPS = Set["PSA", "TV", "UK"].freeze
  def self.seen(words)
    seen = Set.new
    out = []
    words.each { |w| out << w if seen.add?(w) }
    [out, seen.size, seen.to_a]
  end
  def self.pairs(rows) = rows.flat_map { |t, a, b| [ [ t, a ], [ t, b ] ] }.to_set
  Book = Data.define(:slug, :tags)
  ALL = [ Book.new(slug: "dune", tags: %w[sand worms]), Book.new(slug: "emma", tags: %w[love]), Book.new(slug: "ulysses", tags: %w[dublin day]) ].freeze
  def self.asked(tags)
    asked = Set.new
    twice = tags.reject { |t| asked.add?(t) }
    known = ALL.flat_map(&:tags).to_set
    carried = ALL.select { |b| b.tags.to_set.intersect?(asked) }.map(&:slug)
    "#{asked.to_a.join(",")} #{twice.join(",")} #{known.to_a.join(",")} #{(asked & known).size} #{(asked - known).to_a.join(",")} #{carried.join(",")} #{asked.subset?(known)} #{(asked | SMALL).size}"
  end
  def self.case_15 = asked(%w[sand love sand rain love])
  def self.case_16 = asked([])
  def self.case_17 = asked("day".split(","))
  def self.case_0 = seen(%w[b a b c a d])
  def self.case_1 = (s = Set.new; s << 3 << 1 << 3 << 2; [s.to_a, s.size, s.include?(1), s.include?(9), s.empty?])
  def self.case_2 = (s = Set.new([ 1, 2, 2, 3 ]); t = Set.new([ 3, 4 ]); [(s | t).to_a, (s & t).to_a, (s - t).to_a, (s + t).to_a, s.to_a])
  def self.case_3 = [SMALL.include?("an"), SMALL.include?("the"), SMALL.size, CAPS.to_a, CAPS.include?("TV")]
  def self.case_4 = (s = [ 5, 3, 5, 1 ].to_set; [s.to_a, s.map { _1 * 2 }, s.select(&:odd?).to_a, s.sort, s.min, s.sum])
  def self.case_5 = (a = Set.new([ 1, 2, 3 ]); b = Set.new([ 3, 2, 1 ]); c = Set.new([ 1, 2 ]); [a == b, a == c, a != c, c.subset?(a), a.subset?(c), a.superset?(c), a.intersect?(c), c.disjoint?(Set.new([ 9 ]))])
  def self.case_6 = (s = Set.new; [s.empty?, s.size, s.to_a, s.include?("x"), s.any?])
  def self.case_7 = (s = Set.new(%w[x y]); s.add("y"); s.add("z"); s.merge(%w[z w x]); [s.to_a, s.add?("w").nil?, s.add?("v").nil?, s.to_a])
  def self.case_8 = (ids = [ 4, 9 ].to_set; [[ 1, 4 ], [ 2, 3 ], [ 9, 9 ]].map { |a, b| ids.intersect?([ a, b ].to_set) ? 0 : 1 })
  def self.case_9 = pairs([ [ 1, 10, 11 ], [ 1, 11, 10 ], [ 2, 10, 12 ] ]).size
  def self.case_10 = (s = %w[b a].to_set; t = s.dup; t << "c"; [s.to_a, t.to_a, s.to_set.size, s.to_a.reverse])
  def self.case_11 = (s = Set.new; [ 1, 2, 3, 4 ].each { |i| s << i % 2 }; out = []; s.each { |x| out << x }; [out, s.first, s.count, s.present?, Set.new.blank?])
  def self.case_12 = (s = [ "a", "b" ].to_set { |w| w.upcase }; [s.to_a, s.reject { _1 == "A" }.to_a, s.partition { _1 == "A" }, s.join("-")])
  def self.case_13 = (s = Set.new([ :x, :y ]); s.delete(:x); [s.to_a, s.include?(:y), "y".in?(%w[y].to_set), s === :y])
  def self.case_14 = (words = %w[one two three two one]; said = words.to_set; words.reject { said.include?(_1.reverse) }.size + said.size)
end
