require Rails.root.join("lib/house_rules").to_s

HouseRules.configure do |rules|
  rules.open = -> { Article.where(title: "no such title").exists? }
  rules.greeting = ->(name) { "Good day, #{name}" }
  rules.names = -> { { "door" => "Front", "hall" => Article::KEPT.to_i.to_s } }
end

# The club shares its cable server with others: every stream's name begins with the club's.
module ClubStreams
  private def stream_name_from(streamables)
    name = Array.wrap(streamables).flatten.map { |part| part.try(:to_gid_param) || part.to_param }.join(":")
    name.start_with?("club:") ? name : "club:#{name}"
  end
end
Rails.application.config.to_prepare { Turbo::Streams::StreamName.prepend(ClubStreams) unless Turbo::Streams::StreamName < ClubStreams }
