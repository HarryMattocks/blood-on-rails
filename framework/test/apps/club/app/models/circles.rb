# The club's reading circles: a list written once and never changed. Each holds what a program cannot keep in a row:
# a pattern its name is found by, and the years it ran, which may have no end or no beginning.
#
#   Circles.find("the night owl lot")   # => the Night Owls
#   Circles.in_year(2022, :mon)         # => Harbour Readers, The Margin Club
module Circles
  Circle = Data.define(:name, :town, :days, :years, :nickname, :tint) do
    def slug = name.parameterize
    def to_s = name
  end

  # A note on a circle, with one thing more when it is written out as a hash.
  Note = Data.define(:word, :weight) do
    def to_h = super.merge(heavy: weight > 2)
  end

  ALL = [
    [ "Harbour Readers", "Poole", %i[mon thu], 2019.., "Harbou?r", 2 ],
    [ "Night Owls", "Leeds", %i[fri], 2021..2023, "Owls?", 5 ],
    [ "The Margin Club", "York", %i[mon], 2020.., "Margin(?:alia)?", 0 ],
    [ "Poets' Corner", "Bath", %i[sat sun], ..2022, "Poets", 1 ],
    [ "Zoë's Table", "Hull", %i[thu], 2024..2024, "Zo[ëe]", 3 ]
  ].map { |name, town, days, years, nickname, tint| Circle.new(name:, town:, days:, years:, nickname: /\b#{nickname}\b/i, tint:) }.freeze

  # What a thing of the club is called in an address, and back: "circle:poole", "note:late".
  KINDS = { "circle" => Circle, "note" => Note }.freeze
  def self.kind_param(thing, word) = "#{KINDS.key(thing.class)}:#{word}"

  def self.of_kind?(thing, kind) = KINDS[kind] ? thing.is_a?(KINDS[kind]) : false

  def self.key_of(text, fallback)
    kind, rest = text.split(":", 2)
    return [ KINDS[kind], rest ] if KINDS[kind] && rest.present?
    [ Circle, fallback ] if fallback.present?
  end

  def self.find(words) = ALL.find { words.to_s.match?(_1.nickname) }
  def self.find_by_slug(slug) = ALL.find { _1.slug == slug.to_s }

  def self.in_year(year, day = nil)
    ALL.select { |circle| circle.years.cover?(year) && (day.nil? || circle.days.include?(day.to_sym)) }
  end

  def self.any_in?(year) = ALL.any? { _1.years.cover?(year) }
  def self.all_in?(year) = ALL.all? { _1.years.cover?(year) }
  def self.none_like?(words) = ALL.none? { words.to_s.match?(_1.nickname) }
  def self.count_like(words) = ALL.count { words.to_s.match?(_1.nickname) }
  def self.not_in(year) = ALL.reject { _1.years.cover?(year) }

  # What is said of a circle: each rule says its own.
  module Rules
    module Short
      def self.call(circle) = circle.name.size < 12 ? [ "short" ] : []
    end

    module Bright
      def self.call(circle) = circle.tint > 1 ? [ "bright #{circle.tint}" ] : []
    end

    module Weekend
      def self.call(circle) = circle.days.include?(:sat) ? [ "weekend", circle.town.downcase ] : []
    end

    ALL = [ Short, Bright, Weekend ].freeze
    MOST = 3
  end

  def self.notes(circle) = Rules::ALL.flat_map { |rule| rule.call(circle) }
end
