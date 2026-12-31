# WordBoard and Titles: what the process keeps between requests.
class BoardsController < ApplicationController
  allow_unauthenticated_access

  def show
    WordBoard::INSTANCE.clear if params[:clear].present?
    WordBoard::INSTANCE.note(params[:word]) if params[:word].present?
    title = params[:id].present? ? Titles.of(params[:id].to_i) : ""
    render plain: "#{WordBoard::INSTANCE.said} || #{title} || #{Titles.known}"
  end
end
