# What the ledger asks of the schema it was built with: which columns a list of entries is read with.
module LedgerFacts
  module_function

  def slugged? = defined?(Entry) && Entry.column_names.include?("slug")
  def shelved? = defined?(Entry) && Entry.column_names.include?("shelf")

  def rows = Entry.order(:id).limit(3).pluck(:id, :title, *(slugged? ? [ :slug ] : []), *(shelved? ? [ :amount ] : [])).map { |row| row.join("~") }
end
