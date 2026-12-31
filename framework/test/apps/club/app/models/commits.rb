require "sqlite3"

# Whether anyone committed to the database since it last looked, as a process sees it through a read-only connection
# of its own: PRAGMA data_version counts the commits of other connections, on the same connection.
class Commits
  def initialize
    @lock = Mutex.new
    @changes = 0
  end

  def changes
    @lock.synchronize do
      database = File.expand_path(ActiveRecord::Base.connection_db_config.database)
      @observer ||= SQLite3::Database.new(database, readonly: true)
      version = @observer.get_first_value("PRAGMA data_version")
      if @version != version
        @changes += 1
        @version = version
      end
      @changes
    end
  end

  def close
    @lock.synchronize do
      @observer&.close
      @observer = @version = nil
    end
  end

  INSTANCE = new
end
