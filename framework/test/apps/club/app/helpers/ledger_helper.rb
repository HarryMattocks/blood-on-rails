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
end
