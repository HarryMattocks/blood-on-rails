# What the process remembers for a few seconds, so that a page need not ask the database again for what hardly
# changes. A value asked for with `warm: true` is also worked out again by a thread of the process before it lapses,
# so that no reader waits for it.
module Recall
  TTL = 15.seconds
  WARM_EVERY = 4.seconds
  WARM_FOR = 10.minutes
  Warm = Struct.new(:ttl, :block, :read_at, :refreshed_at)
  STARTING = Mutex.new

  mattr_accessor :store, default: ActiveSupport::Cache::MemoryStore.new(size: 4.megabytes)
  mattr_accessor :keep_warm, default: ENV["CLUB_KEEP_WARM"] != "0"
  mattr_accessor :warm_keys, default: Concurrent::Map.new

  module_function

  def fetch(key, ttl: TTL, warm: false, &block)
    remember(key, ttl, block) if warm && keep_warm
    store.fetch(key, expires_in: ttl, &block)
  end

  # Records are kept as their columns, and made records again when they are read.
  def record(key, model, ttl: TTL, warm: false, &block) = records(key, model, ttl:, warm:) { Array(block.call) }.first

  def records(key, model, ttl: TTL, warm: false, &block)
    fetch(key, ttl:, warm:) { block.call.map(&:attributes_before_type_cast) }.map { model.instantiate(_1) }
  end

  def forget(*keys) = keys.each { store.delete(_1) }

  def refresh_warm(now = Process.clock_gettime(Process::CLOCK_MONOTONIC))
    warm_keys.each_pair do |key, warm|
      next warm_keys.delete(key) if now - warm.read_at > WARM_FOR
      next if warm.refreshed_at && now - warm.refreshed_at < warm.ttl - WARM_EVERY * 2
      store.write(key, warm.block.call, expires_in: warm.ttl)
      warm.refreshed_at = now
    rescue StandardError => error
      Rails.logger.warn("Recall: #{key} not refreshed (#{error.class})")
    end
  end

  def remember(key, ttl, block)
    warm_keys.compute_if_absent(key) { Warm.new(ttl, block) }.read_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    start_warming
  end

  def start_warming
    return if @warming == Process.pid
    STARTING.synchronize do
      next if @warming == Process.pid
      @warming = Process.pid
      Concurrent::TimerTask.execute(execution_interval: WARM_EVERY) { Rails.application.executor.wrap { refresh_warm } }
    end
  end

  # The parameter has the name of the module's own store.
  def self.both(keys, store: Rails.cache)
    self.store.write("warm", 3) if keys.include?("warm")
    hits = self.store.read_multi(*keys)
    hits.values.sum.to_i * 10 + store.read_multi(*(keys - hits.keys)).size
  end
end
