# A controller that keeps its fragments its own way: in a store of its own, not when asked to be fresh, and under
# keys with words of its own in front, each with super; among them a list that may be nil.
class JottingsController < ApplicationController
  allow_unauthenticated_access

  STORE = ActiveSupport::Cache::MemoryStore.new(size: 64.kilobytes)

  def show
    @word = params[:word].to_s
  end

  def cache_store = STORE

  def perform_caching
    return false unless super
    params[:fresh].blank?
  end

  def combined_fragment_cache_key(key)
    super([ "jottings", words_version, request.format.to_s, key ])
  end

  private
    # A version that may not be there, and may have nils in it where it is.
    def words_version = params[:v] ? [ params[:v], params[:w].presence, params[:v].size ] : nil
end
