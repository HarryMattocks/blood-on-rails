# The rules of the house, as plain text: the same for everybody, so a browser that has them is told so (304).
class RulesController < ApplicationController
  allow_unauthenticated_access

  def show
    render plain: "No running by the pool.\nNo #{Article::TOPICS.join(" or ")} after midnight.\n"
  end
end
