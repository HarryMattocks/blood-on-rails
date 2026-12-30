# The library's guide: questions under topics, each answer a text with values of its own, and what a page knows
# about its own address.
module GuideHelper
  TOPICS = { borrowing: %i[how_long how_many], returning: %i[late lost] }.freeze
  KEPT = %w[q page].freeze
  HOST = { host: "books.example", protocol: "https", port: nil }.freeze
  RENEW_EVERY = 6.months
  KEEP_FOR = 2.years
  GRACE = 36.hours

  def guide_topics = TOPICS.map { |key, questions| { key:, title: t("guide.topics.#{key}"), questions: questions.map { guide_question(_1) } } }

  def guide_here(path) = current_page?(path) ? "page" : (request.path.start_with?(path) ? "true" : nil)
  def guide_kept = [ request.path, request.query_parameters.slice(*KEPT).to_query.presence ].compact.join("?")
  def guide_pattern = request.route_uri_pattern.to_s
  # What the address asked for, as a hash of the program: for data attributes and for links.
  def guide_marks = request.query_parameters.slice(*KEPT)

  # A numbered part of the page: its heading, then what the page wrote inside the block.
  def guide_sections = (@guide_sections ||= [])

  def guide_section(id, title, &block)
    guide_sections << [ id, title ]
    tag.section(id:, class: "guide-section", aria: { labelledby: "#{id}-title" }) do
      tag.h2(id: "#{id}-title") { safe_join([ tag.span("#{guide_sections.size}.", class: "num"), " ", title ]) } + capture(&block)
    end
  end

  # A picture at two sizes, or one; and marks for a tag that are sometimes there and of several kinds.
  def guide_srcset(one, two) = one == two ? nil : { one => "1x", two => "2x" }
  def guide_data(page) = page.blank? ? nil : { page_no: page.to_i, odd: page.to_i.odd?, label: "p #{page}", inner: { deep: true, n: page.to_i }, none: nil }

  private
    def guide_question(key)
      { key:, question: t("guide.questions.#{key}.question"), answer: t("guide.questions.#{key}.answer", **guide_values(key)), note: I18n.t("guide.notes.#{key}", locale: :en, default: nil) }
    end

    def guide_values(key)
      case key
      when :how_long then { days: 14, months: RENEW_EVERY.in_months.round, years: KEEP_FOR.in_years.round }
      when :late then { fee: Shelf::RATE, grace: GRACE.in_days.round }
      else {}
      end
    end
end
