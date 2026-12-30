# The club's own words, and what is made of them once for each language.
class Phrases
  MADE = Concurrent::Map.new
  Pair = Data.define(:first, :last)
  Tag = Data.define(:key, :name) do
    def initialize(key:, name: nil) = super
  end

  def self.bundle(locale)
    code = I18n.available_locales.find { _1.to_s == locale.to_s } or return nil
    MADE.compute_if_absent(code) do
      words = I18n.with_locale(code) { flatten(I18n.t("date.formats", default: {})) }
      text = "words[#{code}]=#{ERB::Util.json_escape(words.to_json)}"
      [ Digest::SHA256.hexdigest(text)[0, 12].freeze, text.freeze ].freeze
    end
  end

  def self.flatten(hash, prefix = nil)
    hash.each_with_object({}) do |(key, value), out|
      name = [ prefix, key ].compact.join(".")
      value.is_a?(Hash) ? out.merge!(flatten(value, name)) : out[name] = value
    end
  end
end
