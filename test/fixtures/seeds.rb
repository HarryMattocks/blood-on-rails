user = User.create!(email_address: "a@example.test", password: "secret12")
12.times do |i|
  post = Post.create!(title: "Post #{i}", body: "Body & #{i}", published: i.odd?, views: i, rating: 4.5, user: user)
  2.times { |k| post.comments.create!(author: "C#{k}", body: "Hi") }
end
