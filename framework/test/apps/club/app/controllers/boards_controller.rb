# WordBoard and Titles: what the process keeps between requests; Commits: a connection of its own that it keeps.
class BoardsController < ApplicationController
  allow_unauthenticated_access

  def show
    WordBoard::INSTANCE.clear if params[:clear].present?
    WordBoard::INSTANCE.note(params[:word]) if params[:word].present?
    Commits::INSTANCE.close if params[:close].present?
    title = params[:id].present? ? Titles.of(params[:id].to_i) : ""
    how = params[:how].to_s.inquiry
    shown = how.loud? ? "LOUD" : how.quiet? ? "quiet" : "plain"
    render plain: "#{WordBoard::INSTANCE.said} || #{title} || #{Titles.known} || #{Commits::INSTANCE.changes} #{shown} #{guarded?} #{Rails.application.config.club_motto}"
  end

  private
    # As Rails 8.2 asks it, in protect_against_forgery?: the setting, and a session that is there.
    def guarded? = allow_forgery_protection && (!session.respond_to?(:enabled?) || session.enabled?)
end
