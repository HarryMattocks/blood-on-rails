# A seat in the reading room. Its row is written only by one who has read it as it stands now (a lock by version):
# whoever comes second is told it went stale.
class Seat < ApplicationRecord
  has_many :cheers, dependent: :delete_all
  validates :name, presence: true

  # What a screen is told to listen to: nothing for an even number, else where and with what key.
  def pushes(n)
    return {} unless n.odd?
    { push: { url: "wss://club.test/#{name}", channel: "seat", key: (n > 2 ? "k#{n}" : nil) } }
  end

  # One cheer for each who cheers: a second press takes it back.
  def cheer!(who)
    was = cheers.find_by(who:)
    was ? was.destroy! : cheers.create!(who:)
    reload
    !was
  rescue ActiveRecord::RecordNotUnique
    reload
    true
  end
end
