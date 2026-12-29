module ApplicationHelper
  HOUSE = ENV.fetch("CLUB_HOUSE", "Club")
  # A house may have a motto. One that has none when the app is built has to be built again to get one.
  MOTTO = ENV["CLUB_MOTTO"]

  def house_line = "#{HOUSE}: #{Article::TOPICS.join(", ")}"
end
