# Fragments of pages kept in Rails.cache as Rails keeps them: by the page, by a helper of the club's own around
# `cache`, through the controller's own read_fragment and write_fragment, by hand, and a collection at a time.
class FragmentsController < ApplicationController
  allow_unauthenticated_access
  fragment_cache_key "club"
  fragment_cache_key { params[:shelf].presence || "all" }
  before_action :gather

  # A house rule around Rails' own `cache`: with ?house, every fragment is under the house's name and kept for five
  # minutes unless the page says otherwise. Only these pages have it.
  module House
    def cache(name = {}, options = {}, &block)
      params[:house].present? ? super([ "house", name ], { expires_in: 5.minutes }.merge(options), &block) : super
    end
  end
  helper House

  def page = render(:page)
  def cards = render(:cards)
  def house = render(:house)
  def hand = render(:hand)

  # Kept a minute and a half where the page does not say, and read back as Rails reads it.
  def write_fragment(key, content, options = nil) = super(key, content, { expires_in: 90 }.merge(options || {}))
  def read_fragment(key, options = nil) = super

  private
    def gather
      @stamp = params[:stamp].to_s
      @articles = Article.order(:id).limit(3)
      @first = @articles.first
      @comments = Comment.order(:id).limit(3)
    end
end
