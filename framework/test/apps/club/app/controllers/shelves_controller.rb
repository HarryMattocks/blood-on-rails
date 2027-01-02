# A small store in memory, filled and asked in the order a request says: what it keeps past its size is what
# MemoryStore keeps (the expired first, then the least recently used, down to three quarters of its size).
class ShelvesController < ApplicationController
  SMALL = ActiveSupport::Cache::MemoryStore.new(size: 3000)
  NAMES = %w[a b c d e f g h].freeze
  allow_unauthenticated_access

  # do=w:a:700,r:a,e:b,d:c,t:d:700 (write, read, exist?, delete, write for a second)
  def show
    NAMES.each { |name| SMALL.delete(name) } if params[:clear].present?
    params[:do].to_s.split(",").each do |step|
      how, name, size = step.split(":")
      case how
      when "w" then SMALL.write(name, "x" * size.to_i)
      when "t" then SMALL.write(name, "x" * size.to_i, expires_in: 1.second)
      when "r" then SMALL.read(name)
      when "e" then SMALL.exist?(name)
      when "d" then SMALL.delete(name)
      end
    end
    render plain: NAMES.map { |name| SMALL.exist?(name) ? name : "-" }.join
  end
end
