# Where the club keeps the rendered things of a collection when CLUB_COLLECTIONS=own: a store in memory of its own.
class ClubFragments
  STORE = ActiveSupport::Cache::MemoryStore.new(size: 8.megabytes)
  private_constant :STORE

  def self.store = STORE
end
