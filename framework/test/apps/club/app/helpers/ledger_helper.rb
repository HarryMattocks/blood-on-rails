module LedgerHelper
  # Crumbs gathered while the page is made, and shown at its end.
  def crumb(label, path = nil) = (@crumbs ||= []) << [ label, path ]
  def crumbs = @crumbs || []
end
