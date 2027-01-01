# Stands around what Rails does itself: how a page is rendered, and which forms carry a token.
class FramedController < ApplicationController
  allow_unauthenticated_access
  FULL = %w[layouts/application].freeze
  helper_method :full_page?

  def show
    @how = params[:how]
    case @how
    when "bare" then render layout: false
    when "part" then render partial: "framed/part"
    when "library" then render :show, layout: "library"
    when "clean" then render :clean, layout: false, locals: { html: params[:x].to_s }
    when "parts" then @join = params[:join].present?
      render :parts, locals: { kind: params[:kind], articles: Article.order(:id).limit(2).to_a }
    when "text" then @text = render_to_string(partial: "framed/part", formats: :html)
    end
  end

  # Its own template, which needs what the action gives it.
  def lent
    return redirect_to(articles_path) if params[:how] == "away"
    render locals: { words: %w[lent here], how: params[:how].to_s }
  end

  private
    def full_page? = @full_page == true
    def protect_against_forgery? = super && @how != "open"

    def _render_template(options)
      before = @full_page
      @full_page = full?(options)
      super
    ensure
      @full_page = before
    end

    def full?(options)
      return false unless action_name.present? && request&.format&.html? && !turbo_frame_request?
      return false if options[:partial] || options[:layout] == false
      layout = options[:layout]
      name = layout.respond_to?(:call) ? layout.call(lookup_context, [ :html ], []) : layout
      name = name.virtual_path if name.respond_to?(:virtual_path)
      FULL.include?(name)
    end
end
