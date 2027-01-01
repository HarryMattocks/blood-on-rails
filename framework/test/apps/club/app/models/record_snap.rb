# Records kept as their columns in a store of the process's own, and made records again from them (as an app keeps
# what it reads for a page that is asked again): the store may have them or not.
class RecordSnap
  STORE = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)

  def self.fetch(key)
    key = ActiveSupport::Cache.expand_cache_key([ "snap", key ])
    if snapshot = STORE.read(key)
      return ActiveSupport::JSON.decode(snapshot).map { |name, attributes| name.constantize.instantiate(attributes) }
    end

    records = yield
    snapshot = ActiveSupport::JSON.encode(records.map { |record| [ record.class.name, record.attributes_before_type_cast ] })
    STORE.write(key, snapshot) if snapshot.bytesize <= 100_000
    records
  end
end
