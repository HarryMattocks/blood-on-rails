# One reader at a time through a door: who claims it notes so in the process (so as not to ask the cache again at
# once) and writes a lock into the cache; who leaves lets both go.
module Turnstile
  TRIED = Concurrent::Map.new
  RETRY = 30.seconds
  LOCK_TTL = 60.seconds

  class << self
    def claim(door)
      lock = lock_key(door)
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return false if (at = TRIED[lock]) && now - at < RETRY
      TRIED[lock] = now
      Rails.cache.write(lock, true, unless_exist: true, expires_in: LOCK_TTL)
    end

    def release(door)
      Rails.cache.delete(lock_key(door))
      TRIED.delete(lock_key(door))
    end

    private
      def lock_key(door) = "turnstile/lock/#{door}"
  end
end
