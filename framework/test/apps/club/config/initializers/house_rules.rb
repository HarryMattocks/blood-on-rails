require Rails.root.join("lib/house_rules").to_s

HouseRules.configure do |rules|
  rules.open = -> { Article.where(title: "no such title").exists? }
  rules.greeting = ->(name) { "Good day, #{name}" }
  rules.names = -> { { "door" => "Front", "hall" => Article::KEPT.to_i.to_s } }
end
