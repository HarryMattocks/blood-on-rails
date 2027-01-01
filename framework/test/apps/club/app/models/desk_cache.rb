# Pages the desk keeps in the process, each under its key, rendered once under a lock chosen by the key (as a cache of
# whole pages keeps them).
class DeskCache
  def self.instance = INSTANCE

  def initialize
    @mutex = Mutex.new
    @entries = {}
    @locks = Array.new(4) { Mutex.new }
  end

  def read(key) = @mutex.synchronize { @entries[key] }
  def write(key, body) = @mutex.synchronize { @entries[key] ||= body }
  def size = @mutex.synchronize { @entries.size }

  def synchronize_render(key, &block)
    @locks[[ key, @locks.length ].hash % @locks.length].synchronize(&block)
  end

  INSTANCE = new
end
