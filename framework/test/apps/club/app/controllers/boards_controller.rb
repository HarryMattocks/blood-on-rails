# WordBoard and Titles: what the process keeps between requests; Commits: a connection of its own that it keeps.
class BoardsController < ApplicationController
  # A small store of the board's own: what goes past its size pushes out what was there before.
  SHELF = ActiveSupport::Cache::MemoryStore.new(size: 2.kilobytes)
  allow_unauthenticated_access
  # Versions of the board's own, past those of the club, and what a browser below them gets: a block, or a method.
  allow_browser versions: { safari: 18.1, chrome: 125, firefox: 130, opera: 110, ie: false },
                block: -> { render plain: "too old for the board", status: :upgrade_required }, if: -> { params[:gate] == "one" }
  allow_browser versions: { chrome: 130 }, block: :too_old, if: -> { params[:gate] == "two" }

  # Where there is a policy: this page's own sources for styles and a worker, and none at all when asked for bare.
  content_security_policy if: -> { request.content_security_policy } do |policy|
    if sources = policy.directives["style-src"]
      policy.directives["style-src"] = (sources - [ "'unsafe-inline'" ]) | [ "https://styles.example.com" ]
    end
    policy.worker_src "#{request.host_with_port}/board-worker.js", :self
    policy.object_src :none if params[:strict].present?
  end
  content_security_policy false, if: -> { params[:bare].present? }

  def show
    WordBoard::INSTANCE.clear if params[:clear].present?
    WordBoard::INSTANCE.note(params[:word]) if params[:word].present?
    Commits::INSTANCE.close if params[:close].present?
    if params[:fill].present?
      n = params[:fill].to_i.clamp(1, 20)
      n.times { |i| SHELF.write("fill-#{i}", "x" * 400) }
      return render plain: SHELF.read("fill-#{n - 1}").to_s.size.to_s
    end
    return render plain: "#{SHELF.read("fill-#{params[:look].to_i}").to_s.size} #{SHELF.exist?("fill-0")}" if params[:look].present?
    title = params[:id].present? ? Titles.of(params[:id].to_i) : ""
    how = params[:how].to_s.inquiry
    shown = how.loud? ? "LOUD" : how.quiet? ? "quiet" : "plain"
    render plain: "#{WordBoard::INSTANCE.said} || #{title} || #{Titles.known} || #{Commits::INSTANCE.changes} #{shown} #{guarded?} #{Rails.application.config.club_motto} #{config.relative_url_root.inspect}"
  end

  private
    def too_old = head(:upgrade_required)
    # As Rails 8.2 asks it, in protect_against_forgery?: the setting, and a session that is there.
    def guarded? = allow_forgery_protection && (!session.respond_to?(:enabled?) || session.enabled?)
end
