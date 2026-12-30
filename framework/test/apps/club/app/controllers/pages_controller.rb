class PagesController < ApplicationController
  allow_unauthenticated_access

  def show
    @page = params[:page]
    @kind = params[:kind].presence || "none"
  end
end
