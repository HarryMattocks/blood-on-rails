# What the club knows of the page's language. None of it is the same for every request: it hangs on I18n.locale.
module Tongue
  DIRS = { ar: "rtl" }.freeze

  def self.dir = DIRS.fetch(I18n.locale, "ltr")
  def self.pair = %w[a b].to_sentence
  def self.greeting = I18n.t("tongues.same") + " / " + I18n.t("tongues.here")
  # In a language that is named: the same whatever the page's is.
  def self.named(locale) = I18n.t("tongues.title", locale:)
  def self.english = I18n.with_locale(:en) { I18n.t("tongues.here") }
end
