ada = User.create!(email_address: "ada@example.com", password: "correct horse")
bob = User.create!(email_address: "bob@example.com", password: "battery staple")
base = Time.utc(2026, 12, 1, 9)
47.times do |i|
  a = (i.even? ? ada : bob).articles.create!(title: "Article #{i + 1}#{" & <friends>" if i % 7 == 0}", body: "First paragraph of number #{i + 1}. " * (3 + i % 5) + "\n\nSecond one\nwith a line break & <b>marks</b>.",
    status: %i[published published draft archived][i % 4], featured: i % 5 == 0, created_at: base + i.hours)
  (i % 4).times { |k| a.comments.create!(author: "Reader #{k}", body: "Comment #{k} on #{a.title}", created_at: base + i.hours + k.minutes) }
end
