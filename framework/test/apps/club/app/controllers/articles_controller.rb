class ArticlesController < ApplicationController
  allow_unauthenticated_access only: %i[index show]
  before_action :set_article, only: %i[show edit update destroy publish]
  before_action :require_author, only: %i[edit update destroy publish]

  def index
    @page = [ params[:page].to_i, 1 ].max
    scope = Article.visible_to(current_user)
    scope = scope.where("title LIKE ?", "%#{params[:q]}%") if params[:q].present?
    @total = scope.count
    @pages = (@total / Article::PER_PAGE.to_f).ceil
    @articles = scope.includes(:user).recent.page(@page)
  end

  def show
    @comments = @article.comments.oldest_first
    @comment = Comment.new
  end

  def new
    @article = Article.new
  end

  def edit
  end

  def create
    @article = current_user.articles.build(article_params)
    if @article.save
      redirect_to @article, notice: "Article saved."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @article.update(article_params)
      redirect_to @article, notice: "Article saved."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @article.destroy!
    redirect_to articles_path, notice: "Article deleted.", status: :see_other
  end

  def publish
    @article.publish!
    redirect_to @article, notice: "Published."
  end

  private
    def set_article
      @article = Article.visible_to(current_user).find(params[:id])
    end

    def require_author
      redirect_to articles_path, alert: "That is not your article." unless @article.written_by?(current_user)
    end

    def article_params
      params.require(:article).permit(:title, :body, :featured)
    end
end
