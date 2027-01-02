# Somebody cheering a seat on. The seat keeps the number of its cheers itself (counter_cache).
class Cheer < ApplicationRecord
  belongs_to :seat, counter_cache: true
  validates :who, presence: true
end
