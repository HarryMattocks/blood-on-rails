# Fragments of pages kept in Rails.cache as Rails keeps them: by the page, by a helper of the club's own around
# `cache`, through the controller's own read_fragment and write_fragment, by hand, and a collection at a time.
class FragmentsController < ApplicationController
  allow_unauthenticated_access
  fragment_cache_key "club"
  fragment_cache_key { params[:shelf].presence || "all" }
  fragment_cache_key { params[:row].presence }
  before_action :gather

  # A house rule around Rails' own `cache`: with ?house, every fragment is under the house's name and kept for five
  # minutes unless the page says otherwise. Only these pages have it.
  module House
    def cache(name = {}, options = {}, &block)
      params[:house].present? ? super([ "house", name ], { expires_in: 5.minutes }.merge(options), &block) : super
    end
  end
  helper House

  # Many fragments read at once: first what is near, then what is in the cache, which is kept near from then on.
  module Two
    def near_many(keys)
      names = keys.map { |k| controller.combined_fragment_cache_key(cache_fragment_name(k)) }
      hits = NEAR.read_multi(*names)
      missing = names - hits.keys
      return hits if missing.empty?
      found = controller.cache_store.read_multi(*missing)
      found.each { |k, v| NEAR.write(k, v, expires_in: 20.seconds) unless v.nil? }
      hits.merge(found)
    end

    def near_one(key, kept:, &block)
      name = cache_fragment_name(key)
      whole = controller.combined_fragment_cache_key(name)
      return kept[whole].html_safe if kept.key?(whole)
      html = capture(&block)
      controller.write_fragment(name, html, expires_in: 1.minute)
      html
    end
  end
  helper Two

  def page = render(:page)
  def cards = render(:cards)
  def house = render(:house)
  def hand = render(:hand)
  def near = render(:near)
  def many = render(:many)

  # Kept a minute and a half where the page does not say, and read back as Rails reads it.
  # A thing of the club's own that says its key.
  class Keyed
    def initialize(name) = @name = name
    def cache_key = [ "keyed", @name.presence ].compact.join("-")
  end

  # With `near:` it is also kept that long in the process itself, and looked for there first.
  NEAR = ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)
  def write_fragment(key, content, options = nil)
    options = { expires_in: 90 }.merge(options || {})
    return super(key, content, options) unless options[:near]
    super(key, content, options.except(:near)).tap { |kept| NEAR.write(combined_fragment_cache_key(key), kept.to_str, expires_in: [ options[:near], options[:expires_in] ].min) }
  end
  def read_fragment(key, options = nil)
    return super unless options.is_a?(Hash) && options[:near]
    name = combined_fragment_cache_key(key)
    kept = NEAR.read(name)
    return kept.html_safe unless kept.nil?
    value = super(key, options.except(:near))
    NEAR.write(name, value.to_str, expires_in: options[:near]) unless value.nil?
    value
  end

  private
    def gather
      @stamp = params[:stamp].to_s
      @articles = Article.order(:id).limit(3)
      @first = @articles.first
      @shelf = Keyed.new(params[:shelf].to_s)
      @comments = Comment.order(:id).limit(3)
    end
end
