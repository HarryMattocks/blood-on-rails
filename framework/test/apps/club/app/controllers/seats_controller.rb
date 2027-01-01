# Seats and their lock by version: a seat written twice from one reading is written once, and the second writer is
# told so. Every way in is a plain address, so that the club's tests can walk them in order.
class SeatsController < ApplicationController
  # A seat taken so many times more; made when nobody has taken it yet.
  def take
    seat = Seat.find_by(name: params[:name].to_s) || Seat.create!(name: params[:name].to_s)
    seat.taken += params[:by].presence&.to_i || 1
    seat.save!
    render plain: line(seat)
  end

  def show
    render plain: line(Seat.find_by!(name: params[:name].to_s))
  end

  # Two readers of one seat: the first to write wins; the second is told the seat went stale, and nothing is written.
  def clash
    first = Seat.find_by!(name: params[:name].to_s)
    second = Seat.find_by!(name: params[:name].to_s)
    first.update!(taken: first.taken + 1)
    said = begin
      second.update!(taken: second.taken + 10)
      "written"
    rescue ActiveRecord::StaleObjectError
      "stale"
    end
    render plain: "#{said}: #{line(first)} | #{line(second)} | #{line(Seat.find(second.id))}"
  end

  # The same two, and nobody there to be told: Rails answers that the two are at odds.
  def clash_loud
    first = Seat.find_by!(name: params[:name].to_s)
    second = Seat.find_by!(name: params[:name].to_s)
    first.update!(taken: first.taken + 1)
    second.update!(taken: second.taken + 10)
    render plain: line(second)
  end

  # Nothing changed is nothing written: the version stays where it was.
  def same
    seat = Seat.find_by!(name: params[:name].to_s)
    seat.taken = seat.taken
    render plain: "#{seat.save} #{line(seat)} | #{line(Seat.find(seat.id))}"
  end

  # A seat given up by one who read it before another wrote it, or by one who read it last.
  def leave
    first = Seat.find_by!(name: params[:name].to_s)
    second = Seat.find_by!(name: params[:name].to_s)
    first.update!(taken: 0) if params[:late]
    said = begin
      second.destroy!
      "gone"
    rescue ActiveRecord::StaleObjectError
      "stale"
    end
    render plain: "#{said}: #{Seat.where(name: params[:name].to_s).count}"
  end

  # One more, by one reader among many at once: whoever is told the seat went stale has written nothing.
  def bump
    seat = Seat.find_by!(name: params[:name].to_s)
    seat.taken += 1
    seat.save!
    render plain: "ok"
  rescue ActiveRecord::StaleObjectError
    render plain: "stale"
  end

  private
    def line(seat) = "#{seat.name} #{seat.taken} v#{seat.lock_version}"
end
