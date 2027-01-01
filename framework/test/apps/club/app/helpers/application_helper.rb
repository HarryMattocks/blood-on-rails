module ApplicationHelper
  HOUSE = ENV.fetch("CLUB_HOUSE", "Club")
  # A house may have a motto. One that has none when the app is built has to be built again to get one.
  MOTTO = ENV["CLUB_MOTTO"]

  def house_line = "#{HOUSE}: #{Article::TOPICS.join(", ")}"

  private
    # Forms to one address carry no token; FramedHelper's token_tag comes first and hands on here with super.
    def token_tag(token = nil, form_options: {})
      form_options[:action] == "/ways/tokenless" ? "".html_safe : super
    end
end
