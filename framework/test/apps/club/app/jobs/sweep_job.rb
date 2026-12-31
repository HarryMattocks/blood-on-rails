# One sweep at a time, and two of a room at a time: the rest wait until there is a place (CLUB_QUEUE=1).
class SweepJob < ApplicationJob
  limits_concurrency to: 1, key: "the_hall", duration: 20.minutes
  retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 3

  def perform(id) = Rails.logger.info("swept #{id}")
end
