# A validator of the club's own: no shouting in the ledger.
#   validates :body, calm: true
class CalmValidator < ActiveModel::EachValidator
  MARKS = 2

  def validate_each(record, attribute, value)
    return unless value.to_s.end_with?("!" * MARKS)
    record.errors.add(attribute, options[:message] || "is too loud")
  end
end
