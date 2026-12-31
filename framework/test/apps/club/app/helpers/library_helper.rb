# What the library's pages ask of Action View: joining what is HTML with what is not, blocks that give their
# content by their value, and a text that is HTML only sometimes.
module LibraryHelper
  SEP = " · "

  def dotted(*parts) = safe_join(parts.flatten.compact, SEP)
  def pill(text, strong: false) = strong ? tag.strong(text) : text

  def book_line(book)
    tag.li(class: "book") do
      next tag.em(book.title) if book.long?
      book.title
    end
  end

  # Which sheets a page needs, read from the page itself; and which modules its entry reaches, read from their sources.
  MARKS = { "application" => /(?<![\w-])(?:panel|book)(?![\w-])/, "print" => /(?<![\w-])never-there/ }.freeze
  IMPORT = /^\s*import\s*["']([^"']+)["']/

  def page_sheets(html = content_for(:layout))
    classes = html.to_s.scan(/class="([^"]*)"/).join(" ")
    MARKS.filter_map { |sheet, mark| sheet if classes.match?(mark) }
  end

  def page_sheet_tags
    sheets = page_sheets
    stylesheet_link_tag(*sheets, "data-turbo-track": "dynamic") if sheets.any?
  end

  def module_links = safe_join(reached([ "application" ]).map { |name| tag.link(rel: "modulepreload", href: packages[name]) }, "\n")

  def packages = @packages ||= Rails.application.importmap.preloaded_module_packages(resolver: self).to_h { |url, package| [ package.name, url ] }

  def imports_of(name)
    return [] unless packages.key?(name)
    asset = Rails.application.assets.load_path.find("#{name}.js")
    asset ? asset.content.to_s.scan(IMPORT).flatten.uniq : []
  end

  def reached(names)
    seen = []
    queue = names.dup
    while (name = queue.shift)
      next if seen.include?(name) || !packages.key?(name)
      seen << name
      queue.concat(imports_of(name))
    end
    seen
  end

  def boxed(title, tone: nil)
    content_tag(:section, class: [ "box", tone ].compact.join(" ")) do
      tag.h2(title) + tag.p(yield)
    end
  end

  # What a tag of the desk carries while the desk is open; nothing when it is shut.
  def desk_attributes(open)
    return {} unless open
    { data: { desk_open: true, controller: "desk", action: "desk:ring->desk#answer desk:knock->desk#open" } }
  end

  # When a wait ends and what to say of it: nothing at all for no number, and no time for the first.
  def waiting_note(n)
    return [] unless n.to_i.positive?
    [ (n.to_i if n.to_i > 1), "after #{n}" ]
  end

  # Whether every part of a score is there, and whether any word of a line shouts.
  def score_line(a, b) = [ a.presence&.to_i, b.presence&.to_i ].then { |games| games.all?(Integer) ? games.join("-") : "no score" }
  def shouted?(line) = line.to_s.split.any?(/\A[A-Z]{2,}\z/) && line.to_s.split.none?(Integer)

  # The word for a kind of piece, be it given as a word, as a piece's own status, or not at all.
  def kind_word(kind) = %w[draft published archived].include?(kind.to_s) ? t("guide.kinds.#{kind.to_s == "archived" ? "lent" : kind}") : kind.to_s.humanize

  # The titles of what it is handed, be it pieces one by one, a query of them, or nothing.
  def titles_of(*pieces) = pieces.compact.uniq.map(&:title).join(" + ")

  # Where the desk points its readers, each with a word for it.
  WAYS = [ { path: "/library/guide", word: :guide, n: 1 }, { path: "/library/colours", word: :colours, n: 2 } ].freeze

  # The two sides of "A v B", each by the name its group has.
  SIDES = /\A(?<first_name>[^v]+?)\s*(?:\((?<first_seed>\d+)\))?\s+v\s+(?<second_name>[^(]+?)\s*(?:\((?<second_seed>\d+)\))?\z/
  def sides_of(line)
    m = SIDES.match(line) or return "no sides"
    side = ->(which) { "#{m["#{which}_name"]}#{" seeded #{m["#{which}_seed"]}" if m["#{which}_seed"]}" }
    "#{side.("first")} against #{side.("second")}"
  end

  # What a slip is given beside its word: one of several hashes, by what the word and its place are.
  def slip_locals(word, at)
    shelf = at.even? ? "top" : "low"
    return slip_notes(word, late: at > 3) if word.start_with?("p")
    at > 1 ? { shelf: } : { shelf:, tone: :quiet }
  end

  def slip_notes(word, late:)
    return { notes: [ word.size.to_s, word.upcase ], late: } if word.size > 4
    word.empty? ? {} : { notes: [] }
  end
end
