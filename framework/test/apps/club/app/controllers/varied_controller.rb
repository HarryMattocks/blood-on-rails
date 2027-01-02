# The Vary an answer has: the one Rails puts in with a render, the app's own before it, and what the app reads of it
# after the render (in the action and in an after_action).
class VariedController < ApplicationController
  allow_unauthenticated_access
  after_action :tell_vary

  def show
    response.headers["Vary"] = "Origin" if params[:before].present?
    render plain: "varied"
    response.headers["X-Vary-After-Render"] = response.headers["Vary"].to_s if params[:read].present?
    response.headers["Vary"] = "#{response.headers["Vary"]}, Cookie" if params[:add].present?
  end

  private
    def tell_vary = response.headers["X-Vary-Seen"] = response.headers["Vary"].to_s
end
