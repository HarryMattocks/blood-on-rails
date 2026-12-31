# A store of the house's own beside the cache, in a folder of this server alone: an object of a gem, which only the
# app's own Ruby can ask. (Each server has its own: the port and the process are in the folder's name.)
SIDE_STORE = ActiveSupport::Cache::FileStore.new(Rails.root.join("tmp", "side-#{ENV.fetch("PORT", "0")}-#{Process.pid}"))
