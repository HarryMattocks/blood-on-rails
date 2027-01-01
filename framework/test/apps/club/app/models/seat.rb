# A seat in the reading room. Its row is written only by one who has read it as it stands now (a lock by version):
# whoever comes second is told it went stale.
class Seat < ApplicationRecord
  validates :name, presence: true
end
