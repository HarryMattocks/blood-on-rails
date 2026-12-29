module ApplicationHelper
  HOUSE = ENV.fetch("CLUB_HOUSE", "Club")

  def house_line = "#{HOUSE}: #{Article::TOPICS.join(", ")}"
end
