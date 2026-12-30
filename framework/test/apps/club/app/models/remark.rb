# A comment seen from its writer's side: writers are known by name, not by number.
class Remark < ApplicationRecord
  self.table_name = "comments"

  belongs_to :sample, class_name: "Remark", foreign_key: :author, primary_key: :author, optional: true
  has_many :others, class_name: "Remark", foreign_key: :author, primary_key: :author
end
