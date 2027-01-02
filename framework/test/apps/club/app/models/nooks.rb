# Three places the club keeps small things in memory, each with a store of its own that is there from the start or
# from the first time it is asked for. None of them is ever another store: they are only filled.
module Nooks
  # Work for later on a thread of a pool the club keeps: made the first time it is asked for. One thread, so that two
  # works posted in one request have an order in Rails too.
  module Later
    def self.pool = @pool ||= Concurrent::FixedThreadPool.new(1)

    # As the large app does it: the pool's own kind is asked, and the work is wrapped.
    def self.later(&work)
      pool.is_a?(Concurrent::ThreadPoolExecutor) ? pool.post { wrapped(&work) } : pool.post(&work)
    rescue Concurrent::RejectedExecutionError
      nil
    end

    def self.wrapped
      yield
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!(:all)
    end
  end

  # Holds an answer, or a lambda that gives it when asked: written where the asker is, called from in here.
  Asker = Data.define(:ask) do
    def answer = ask.respond_to?(:call) ? ask.call : ask
  end

  # Takes its things by name; what is not given is what it says here.
  def self.kw_take(a:, b: "bee", c: nil, d: 4) = "#{a}|#{b}|#{c.inspect}|#{d}"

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

  # Worked out once for a key and kept by the process. Nothing but the key goes into it, so whoever works it out puts
  # the same there: it is still there after a request somebody else answered.
  module Spelled
    MADE = Concurrent::Map.new

    def self.out(word, times = 2, by: nil) = MADE.compute_if_absent([ word, times ]) { (1..times).map { word.upcase }.join("-").freeze }
    def self.kept = MADE.size
  end

  # Read first and filled after: what comes back is what the block gave, or whatever was kept the time before. That
  # nothing was found is kept as a word, so that it is not looked for again.
  module Hatch
    NOTHING = :__nothing_in_the_hatch__
    @store = ActiveSupport::Cache::MemoryStore.new

    def self.fetch(key)
      kept = @store.read(key)
      return kept unless kept.nil?

      made = yield
      @store.write(key, made, expires_in: 60)
      made
    end

    def self.take(key)
      raw = fetch(key) do
        made = yield
        made.nil? ? NOTHING : made
      end
      raw == NOTHING ? nil : raw
    end
  end
end
