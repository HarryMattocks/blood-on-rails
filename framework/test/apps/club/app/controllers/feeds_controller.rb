# A controller without cookies, session or flash in an app that has them.
class FeedsController < ActionController::API
  def show = render(json: { titles: Article.order(:id).limit(2).pluck(:title), at: params[:at].to_s, t: "<i>&</i>" })
end
