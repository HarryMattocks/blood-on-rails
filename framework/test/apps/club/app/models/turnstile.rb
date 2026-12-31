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
      TRIED.each_pair { |k, t| TRIED.delete(k) if now - t > LOCK_TTL } if TRIED.size > 500
      TRIED[lock] = now
      Rails.cache.write(lock, true, unless_exist: true, expires_in: LOCK_TTL)
    end

    def tried = TRIED.size

    def release(door)
      Rails.cache.delete(lock_key(door))
      TRIED.delete(lock_key(door))
    end

    # What is kept for a door and whether somebody is at work on it, asked of the cache in one go.
    def lookup(door)
      key = page_key(door)
      found = Rails.cache.read_multi(key, work_key(key))
      [ found[key], found.key?(work_key(key)), found.size ]
    end

    # The page, and whether it was waited for: nobody waits when there is a page or nobody is at work on one.
    def waited(door)
      page, working = lookup(door)
      page = nil if page && page.to_s.empty?
      return [ page, false ] if page || !working
      sleep 0.01
      [ lookup(door).first, true ]
    end

    def keep(door, body) = Rails.cache.write(page_key(door), body, expires_in: 60.seconds)
    def work(door) = Rails.cache.write(work_key(page_key(door)), true, unless_exist: true, expires_in: 60.seconds)

    def page_key(door) = [ "turnstile/page", door, I18n.locale, door.even?, Date.current ]
    def work_key(key) = [ "turnstile/work", *key ]

    private
      def lock_key(door) = "turnstile/lock/#{door}"
  end
end
