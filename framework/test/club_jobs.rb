# The club's queue after a test run, read back and then run: `bin/rails runner ../../club_jobs.rb` in the club, with
# the database of one side. Prints the jobs as they stand (ids and moments, which differ from side to side, checked
# and left out), runs them with Solid Queue's own worker, and prints what they left. Two sides are the same when
# what this prints is the same.
require "json"
ActionMailer::Base.delivery_method = :test
moment = /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{9}Z\z/
SolidQueue::Job.order(:id).each do |j|
  a = j.arguments
  ok = a["job_id"] == j.active_job_id && a["job_id"].match?(/\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/) && a["enqueued_at"].match?(moment) && a["scheduled_at"].match?(moment)
  wait = (j.scheduled_at - j.created_at).round
  # The moment in the arguments is the row's, to the microsecond the column keeps.
  ok &&= Time.iso8601(a["scheduled_at"]).floor(6) == j.scheduled_at
  where = %w[ready scheduled claimed blocked failed].select { |x| j.public_send("#{x}_execution") }
  puts [ j.class_name, j.queue_name, j.priority, "waits #{wait}", where.join("+"), ok ? "sound" : "UNSOUND", a.except("job_id", "enqueued_at", "scheduled_at").to_json, j.concurrency_key.inspect, j.finished_at.inspect ].join(" ")
  e = j.ready_execution || j.scheduled_execution || j.blocked_execution
  puts "  #{e.class.name.demodulize} #{e.queue_name} #{e.priority} #{e.respond_to?(:scheduled_at) ? (e.scheduled_at == j.scheduled_at) : "-"}"
end
SolidQueue::Semaphore.order(:key).each { |m| puts "semaphore #{m.key} #{m.value} #{(m.expires_at - m.created_at).round(-1)}" }
SolidQueue::BlockedExecution.order(:job_id).each { |b| puts "blocked #{b.job.class_name} #{b.concurrency_key} #{b.queue_name} #{b.priority} #{(b.expires_at - b.created_at).round(-1)}" }
# Those scheduled are made due, as if their time had come, and everything is run by a worker of Solid Queue.
SolidQueue::ScheduledExecution.update_all(scheduled_at: 1.minute.ago)
SolidQueue::ScheduledExecution.dispatch_next_batch(100)
worker = SolidQueue::Worker.new(queues: "*", threads: 1, polling_interval: 0.1)
worker.mode = :inline
t = Thread.new { worker.start }
60.times { break if SolidQueue::ReadyExecution.count.zero? && SolidQueue::ClaimedExecution.count.zero?; sleep 0.25 }
worker.stop
t.join(5)
puts "after: #{SolidQueue::Job.where(finished_at: nil).count} unfinished, #{SolidQueue::FailedExecution.count} failed, #{SolidQueue::Job.where.not(finished_at: nil).count} finished"
SolidQueue::FailedExecution.find_each { |f| puts "  failed: #{f.job.class_name} #{f.error.to_s[0, 200]}" }
Note.order(:id).each { |n| puts "note #{n.entry_id.inspect} #{n.body.inspect}" }
ActionMailer::Base.deliveries.each { |m| puts "mail to #{m.to.join(",")}: #{m.subject}" }
