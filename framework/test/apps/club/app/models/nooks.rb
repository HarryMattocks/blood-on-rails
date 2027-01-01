# Three places the club keeps small things in memory, each with a store of its own that is there from the start or
# from the first time it is asked for. None of them is ever another store: they are only filled.
module Nooks
  # Made as the file is read.
  module Nook
    @store = ActiveSupport::Cache::MemoryStore.new

    def self.fetch(key, &) = @store.fetch(key, expires_in: 60, &)
    def self.kept?(key) = @store.exist?(key)
  end

  # Made when first asked for.
  module Cranny
    def self.store = @store ||= ActiveSupport::Cache::MemoryStore.new
    def self.fetch(key, &) = store.fetch(key, expires_in: 60, &)
  end

  # An attribute with a store to begin with; only a console ever gives it another.
  module Ledge
    mattr_accessor :store, default: ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)

    def self.fetch(key, &) = store.fetch(key, expires_in: 60, &)
    def self.start_again! = self.store = ActiveSupport::Cache::MemoryStore.new
  end
end
