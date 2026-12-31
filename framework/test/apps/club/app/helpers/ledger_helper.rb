module LedgerHelper
  # Crumbs gathered while the page is made, and shown at its end.
  def crumb(label, path = nil) = (@crumbs ||= []) << [ label, path ]
  def crumbs = @crumbs || []

  # Counted once for a page, however often it is asked.
  def tally_of(kind)
    @tallies ||= {}
    @tallies[kind] ||= Tally.where(key: kind.to_s).count
  end

  # The address of an entry's receipt as a small picture, where it is one: on a page an address is a path.
  def receipt_src(entry) = entry.receipt.attached? && entry.receipt.variable? ? url_for(entry.receipt.variant(:thumb)) : nil

  def picture_src(entry)
    picture = entry.picture
    picture.is_a?(String) || picture.nil? ? picture : url_for(picture)
  end

  # What a card says of an entry to the page's scripts: each only where it has something to say.
  def done_data(entry) = (entry.done? ? { card_note: entry.title } : {})
  def kind_data(entry)
    if entry.income? then { card_note: entry.kind, card_kind: "in" }
    elsif entry.amount.to_i > 20 then { card_note: entry.slug.to_s, card_kind: "big" }
    else {}
    end
  end

  # A number in the shapes a page shows it in.
  def shaped(n)
    [ number_with_precision(n, precision: 1, strip_insignificant_zeros: true), number_with_precision(n, precision: 2, delimiter: ","),
      number_with_precision(n * 1000, precision: 3, strip_insignificant_zeros: true, delimiter: " ", separator: ","), number_with_precision(n.to_i, precision: 2, strip_insignificant_zeros: true),
      number_with_delimiter(number_with_precision(n * 100, precision: 1, strip_insignificant_zeros: true)) ].join(" ")
  end

  # An exact number (a price) in its shapes.
  def weighed(prices, n)
    top = prices.max
    "#{top} #{prices.min} #{prices.sort.map(&:to_s)} #{prices.sort_by { |x| x }.first} #{prices.map { |x| x > n }} #{prices.map { |x| n >= x }} #{prices.map { |x| x == n }} #{prices.map { |x| x != 3 }} " \
      "#{prices.map { |x| x == "3.0" }} #{prices.map(&:positive?)} #{prices.map(&:negative?)} #{prices.map(&:round)} #{prices.map { |x| (x <=> top).to_i }} " \
      "#{prices.map { |x| (x.to_f / 7.5).clamp(0, 1).round(3) }} #{prices.map { |x| x.nonzero? ? 1 : 0 }}"
  end

  def priced(price)
    [ number_with_precision(price, precision: 1, strip_insignificant_zeros: true), number_with_precision(price, precision: 0), number_with_precision(price, precision: 3, delimiter: ","),
      number_with_delimiter(number_with_precision(price, precision: 1)) ].join(" ")
  end
end
