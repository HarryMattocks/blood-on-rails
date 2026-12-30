# What a visitor said about cookies, read out of the one that keeps it.
class Choice
  COOKIE = "club_choice".freeze

  def self.from(cookies, strict: false)
    return new("") if strict
    new(cookies[COOKIE])
  end

  def initialize(raw)
    @words = Rack::Utils.parse_query(raw.to_s)
  end

  def allows?(kind) = @words[kind.to_s] == "1"
end
