class PreviewsController < ApplicationController
  allow_unauthenticated_access

  def show
    @article = find_article
    @size = size_of(params[:size])
    @frame = turbo_frame_request_id
  end

  private
    def find_article
      Article.published.find(params[:article_id])
    rescue ActiveRecord::RecordNotFound
      Article.published.first
    end

    def size_of(name)
      params.require(:size)
      "size-#{name}"
    rescue ActionController::ParameterMissing, KeyError
      "size-default"
    end
end
