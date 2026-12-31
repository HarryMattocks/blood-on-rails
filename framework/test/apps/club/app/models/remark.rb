# A comment seen from its writer's side: writers are known by name, not by number.
class Remark < ApplicationRecord
  self.table_name = "comments"

  belongs_to :sample, class_name: "Remark", foreign_key: :author, primary_key: :author, optional: true
  has_many :others, class_name: "Remark", foreign_key: :author, primary_key: :author

  # The latest of the writer's remarks, looked up once.
  def latest
    kept = kept_others
    kept.select { |r| r.id >= id }.last || kept.first
  end

  private
    def kept_others = @kept_others ||= others.to_a.sort_by(&:id)
end
