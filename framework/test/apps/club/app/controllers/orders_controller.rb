# The order of a record's attributes as render json: lists them: as its columns until a save applies its changes,
# then as they were first touched (written, asked whether they changed or what they were), the rest after them.
class OrdersController < ApplicationController
  allow_unauthenticated_access

  def show
    a = Article.find(params[:id])
    case params[:how]
    when "title" then a.update(title: "Retitled #{params[:n]}")
    when "two" then a.update(featured: !a.featured, title: "Two #{params[:n]}")
    when "same" then a.title = a.title; a.save
    when "asked" then a.views = (a.views || 0) + 1; a.changed?; a.body = "#{a.body}."; a.save
    when "was" then a.body_was; a.update(title: "Was #{params[:n]}")
    when "named" then a.status_changed?; a.update(views: 3)
    when "failed" then a.update(title: "")
    when "touch" then a.touch
    when "twice" then a.update(views: 1); a.update(title: "Twice #{params[:n]}")
    when "reload" then a.update(views: 2); a.reload
    end
    render json: a
  end

  def made = render(json: Article.create!(title: "Made #{params[:n]}", body: "A body that is long enough", user_id: 1))

  # Rails 8.1's render json: escapes nothing (escape_json_responses false); JSON elsewhere is the app's own.
  def text = render(json: { t: "<b> &     'q'", n: params[:n].to_s })
end
