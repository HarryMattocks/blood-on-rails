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

  # update_all with a hash of which one column is set on one path only: where it is not set, the column is left alone.
  def move
    changes = { taken: params[:to].to_i, updated_at: Time.current }
    changes[:name] = "#{params[:name]}-moved" if params[:rename]
    moved = Seat.where(name: params[:name].to_s).update_all(changes)
    render plain: "#{moved} #{Seat.where("name like ?", "#{params[:name]}%").order(:id).map { "#{_1.name}=#{_1.taken}" }.join(",")}"
  end

  # The same with an enum's column given its number, as update_all writes it.
  def shelve
    changes = { status: Article.statuses.fetch(params[:to].to_s), views: params[:to].to_s.size }
    changes[:title] = "shelved #{params[:to]}" if params[:rename]
    moved = Article.where(id: params[:id].to_i).update_all(changes)
    render plain: "#{moved} #{Article.where(id: params[:id].to_i).map { "#{_1.title}=#{_1.status}" }.join(",")}"
  end

  # And with a JSON column among them: what was read is merged with a word and written back.
  def remark
    round = Round.find_by(name: "remarkable") || Round.create!(name: "remarkable", marks: { "a" => 1 })
    changes = { marks: round.marks.merge({ source: params[:by].to_s }.stringify_keys) }
    changes[:name] = "remarkable" if params[:rename]
    done = Round.where(id: round.id).update_all(changes)
    render plain: "#{done} #{JSON.generate(Round.find(round.id).marks)} #{Round.find(round.id).name}"
  end

  # A counter kept on the seat: a cheer made counts up, one taken back counts down, and the seat gone takes its cheers.
  def cheer
    seat = Seat.find_by!(name: params[:name].to_s)
    on = seat.cheer!(params[:who].to_s)
    render plain: "#{on} #{seat.cheers_count} #{seat.cheers.count} v#{seat.lock_version}"
  end

  def gone
    seat = Seat.find_by!(name: params[:name].to_s)
    seat.destroy!
    render plain: "gone, #{Cheer.where(seat_id: seat.id).count} cheers left"
  end

  # `seat&.pushes(n) || {}` merged into an answer: the seat may not be there, and what it gives may be empty.
  def listen = render(json: { status: "ok" }.merge(Seat.find_by(name: params[:name].to_s)&.pushes(params[:n].to_i) || {}))

  # Work posted to a pool of threads. Rails answers before it is done; here it is done before the answer. So each
  # of these only says what the request itself did, and the next request (seats/show) shows the work.
  def later
    seat = Seat.find_by!(name: params[:name].to_s)
    seat.update!(taken: seat.taken + 1)
    Seat.taken_later(seat.name, params[:by].to_i)
    Seat.taken_later(seat.name, params[:then].to_i) if params[:then]
    raise ActiveRecord::RecordNotFound if params[:fail]
    render plain: "posted for #{seat.name}"
  end

  def spoilt
    seat = Seat.find_by!(name: params[:name].to_s)
    seat.update!(taken: seat.taken + 1)
    Seat.spoilt_later(seat.name)
    render plain: "posted for #{seat.name}, to be spoilt"
  end

  # The work finds no session; the request has its own, before it posts and after (also after work that failed).
  def current_later
    before = Current.session.present?
    Current.mood = "keen"
    Seat.spoilt_later(params[:name].to_s) if params[:spoil]
    Seat.current_later(params[:name].to_s)
    render plain: "posted, signed in #{before} and still #{Current.session.present?}, #{Current.mood}"
  end

  def marking_later
    Seat.marking_later(params[:name].to_s)
    render plain: "posted"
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

  # One more, come what may: whoever finds the seat stale reads it again and goes once more, three times at most.
  def press
    seat = Seat.find_by!(name: params[:name].to_s)
    other = Seat.find_by!(name: params[:name].to_s)
    other.update!(taken: other.taken + 100) if params[:other]
    tries = 0
    begin
      seat.taken += 1
      seat.save!
    rescue ActiveRecord::StaleObjectError
      seat.reload
      retry if (tries += 1) < 3
      raise
    end
    render plain: "#{tries}: #{line(seat)}"
  end

  # The same through a method that is given what to do; here the seat is written by another before every go, so that
  # it is stale each time, and after the last go the error is handed on.
  def press_hard
    seat = Seat.find_by!(name: params[:name].to_s)
    again_fresh(seat) do
      Seat.where(id: seat.id).update_all("lock_version = lock_version + 1") unless params[:calm]
      seat.update!(taken: seat.taken + 1)
    end
    render plain: line(seat)
  end

  private
    def again_fresh(seat)
      tries = 0
      begin
        yield
      rescue ActiveRecord::StaleObjectError
        seat.reload
        retry if (tries += 1) < 2
        raise
      end
    end

    def line(seat) = "#{seat.name} #{seat.taken} v#{seat.lock_version}"
end
