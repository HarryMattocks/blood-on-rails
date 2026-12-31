# The club's library, in plain Ruby: objects of its own classes, constants that hold them, blocks, hashes, patterns
# and errors of its own. Nothing here is a record.
module Shelf
  class Missing < StandardError; end

  Book = Data.define(:slug, :title, :pages, :tags) do
    def long? = pages > 300
    def to_s = "#{title} (#{pages})"
    def tagged?(tag) = tags.include?(tag)
  end

  # A book out of the house. Two loans of the same book for as long are the same loan.
  class Loan
    attr_reader :book, :days
    attr_accessor :note

    def initialize(book, days: 14)
      @book = book
      @days = days
    end

    def fee = days > 14 ? (days - 14) * RATE : 0
    def ==(other) = other.is_a?(Loan) && book == other.book && days == other.days
  end

  RATE = 5
  OPENED = Time.utc(2000, 3, 1)
  MOVED = Date.new(2024, 1, 1)
  QUIET = %w[love day].to_set.freeze
  ALL = [
    Book.new(slug: "dune", title: "Dune", pages: 412, tags: %w[sand worms]),
    Book.new(slug: "emma", title: "Emma", pages: 280, tags: %w[love]),
    Book.new(slug: "ulysses", title: "Ulysses", pages: 730, tags: %w[dublin day]),
    Book.new(slug: "persuasion", title: "Persuasion", pages: 249, tags: %w[love sea])
  ].freeze
  BY_SLUG = ALL.to_h { [ _1.slug, _1 ] }.freeze
  COUNT = ->(list) { list.size }

  def self.find(slug) = BY_SLUG[slug.to_s] || raise(Missing, "no book #{slug}")
  def self.tagged(tag) = ALL.select { _1.tagged?(tag) }

  def self.sorted(by)
    case by
    when "pages" then ALL.sort_by(&:pages)
    when "long" then ALL.sort_by { |b| [ b.long? ? 0 : 1, b.title ] }
    else ALL.sort_by(&:title)
    end
  end

  # Read where the app is served, not where it is built.
  def self.hours = ENV.fetch("CLUB_LIBRARY_HOURS", "9-17")
  # The picture that stands for a shelf of a number: one of the app's own, by its name.
  def self.picture(n) = "#{n.to_i.odd? ? "book" : "shelf"}.svg"

  # Worked out once: it cannot differ from one request to the next.
  def self.shelves = @shelves ||= ALL.group_by { _1.pages / 300 }.transform_values { |books| books.map(&:slug) }

  def self.each_long
    ALL.each { |b| yield b if b.long? }
  end
end

# The first books by name, in one line.
class Shelf::Digest
  def self.call(...) = new(...).call

  def initialize(count, by: "; ", to: "")
    @count, @by, @to = count, by, to
    @marks = { open: "[", close: "]" }.merge(to: to)
  end

  def call = @marks[:open] + Shelf.sorted("title").first(@count).map(&:slug).join(@by) + @marks[:close] + @marks[:to]
end
