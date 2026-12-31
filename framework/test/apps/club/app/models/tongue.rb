# What the club knows of the page's language. None of it is the same for every request: it hangs on I18n.locale.
module Tongue
  # A module with a `name` of its own, which asks for something, and with the club's words beside it.
  module Plate
    def self.name(of) = "The #{of}"
    def self.motto = "Read on, #{I18n.locale}"
  end
  DIRS = { ar: "rtl" }.freeze

  def self.dir = DIRS.fetch(I18n.locale, "ltr")
  def self.pair = %w[a b].to_sentence
  def self.greeting = I18n.t("tongues.same") + " / " + I18n.t("tongues.here")
  # In a language that is named: the same whatever the page's is.
  def self.named(locale) = I18n.t("tongues.title", locale:)
  # A whole branch of the texts, picked by a key that is worked out: a hash of the words in it.
  def self.mood(name) = I18n.t("tongues.moods.#{name == "loud" ? :loud : :calm}")
  def self.english = I18n.with_locale(:en) { I18n.t("tongues.here") }
end
