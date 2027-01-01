# Runs (app/models/runs.rb), said a line each, and fields whose names are worked out.
class RunsController < ApplicationController
  allow_unauthenticated_access

  def show
    runs = Runs.new(params[:words].to_s.split(","))
    @key = params[:key]
    @lines = [ runs.placed, runs.turned, runs.groups.map { [ _1.name, _1.members ] }, runs.by_name, runs.sums, runs.flags(params[:n].to_i), runs.told.map { |k, h| [ k, h.to_a ] },
      runs.pushed(params[:more], params[:extra].to_s.split(",")), runs.runs, runs.ends, runs.found, runs.later, runs.based ].map(&:inspect)
    @lines << runs.asked(@key).inspect if Runs::READERS.key?(@key)
    first = Article.order(:id).first
    @lines << runs.newest([ first&.created_at, (first.updated_at if first && params[:n]) ]).positive?.to_s
    @loaded = [ first, Entry.order(:id).first ].compact.map { |r| [ r.association(:user).loaded?, r.user&.id, r.association(:user).loaded? ] }
    # Read, named by includes, or asked of nobody: whether Rails has it already.
    fresh = Article.order(:id).first
    @told = [ fresh&.association(:user)&.loaded?.inspect, (fresh && fresh.comments.loaded?).inspect,
      Article.includes(:user, :comments).order(:id).limit(2).map { |x| [ x.association(:user).loaded?, x.comments.loaded? ] }.inspect,
      Article.preload(:comments).order(:id).first&.association(:user)&.loaded?.inspect, Entry.order(:id).includes(:user).first&.association(:user)&.loaded?.inspect ]
    fresh.user = fresh.user if fresh && params[:n]
    @told << fresh&.association(:user)&.loaded?.inspect
    both = [ first, Entry.order(:id).first ].compact
    ActiveRecord::Associations::Preloader.new(records: both, associations: :user).call
    @after = both.map { |r| [ r.association(:user).loaded?, r.user&.id ] }
    @stamp = first && [ first.updated_at.utc.to_fs(:number), first.updated_at.to_date.to_fs(:number), first.updated_at.in_time_zone("Cairo").to_fs(:number) ]
    @lists = (Article.order(:id).limit(2).map(&:title) + Article.order(:id).limit(1).map(&:title)).inspect
    @joined = ([ first ].compact + Article.order(:id).limit(2)).map(&:id).size
  end
end
