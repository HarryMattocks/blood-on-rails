class CommentsController < ApplicationController
  allow_unauthenticated_access only: :create

  def create
    @article = Article.published.find(params[:article_id])
    @comment = @article.comments.new(comment_params)
    if @comment.save
      redirect_to article_path(@article, anchor: "comments"), notice: "Thanks, #{@comment.author}!"
    else
      @comments = @article.comments.oldest_first
      render "articles/show", status: :unprocessable_content
    end
  end

  def destroy
    comment = Comment.find(params[:id])
    return redirect_to(root_path, alert: "Not yours.") unless comment.article.written_by?(current_user)
    comment.destroy
    redirect_to comment.article, notice: "Comment removed.", status: :see_other
  end

  private
    def comment_params = params.expect(comment: [ :author, :body ])
end
