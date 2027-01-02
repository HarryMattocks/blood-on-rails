# A page written out by hand: its template rendered to a text, a mark made of it, and the text sent unless the
# reader has it already (as a list of messages is, where its creator's edits may change it without touching it).
class ListedController < ApplicationController
  allow_unauthenticated_access
  layout false, only: :index

  def index
    @articles = Article.order(:id).limit((params[:n] || "3").to_i)
    if @articles.any?
      body = render_to_string(:index)
      fresh_when etag: Digest::SHA256.hexdigest(body), template: false
      unless performed?
        response.content_type = "text/html"
        self.response_body = body
      end
    else
      head :no_content
    end
  end
end
