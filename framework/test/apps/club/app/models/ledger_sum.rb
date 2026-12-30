# A sum over the ledger, worked out by an object of its own that asks its class.
class LedgerSum
  UNIT = "units"
  def self.unit_for(kind) = kind == "expense" ? "spent" : UNIT
  def initialize(kind) = @kind = kind
  def label = "#{self.class.name} #{self.class.unit_for(@kind)} #{self.class::UNIT}"
end
