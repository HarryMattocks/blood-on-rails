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

  # Work for later, posted from a class method with what it took along: the seat's number set to what was given.
  def self.taken_later(name, by)
    return unless by.positive?
    Nooks::Later.later { where(name:).update_all(taken: by) }
  end

  # Work for later that fails after it has written: what it wrote stays, and nobody hears of the error.
  def self.spoilt_later(name)
    Nooks::Later.later do
      where(name:).update_all(taken: 999)
      raise ArgumentError, "spoilt on purpose"
    end
  end

  # Work for later that asks Current, of which a thread of the pool has nothing: it finds no session there.
  def self.current_later(name)
    Nooks::Later.later { where(name:).update_all(taken: (Current.session ? 1 : 7) + (Current.mood == "calm" ? 0 : 100)) }
  end

  # Work for later that sets something on Current: the next work on that thread would see it. Rails' to do.
  def self.marking_later(name)
    Nooks::Later.later { Current.session = nil; where(name:).update_all(taken: 0) }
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
