class RoomJob < ApplicationJob
  limits_concurrency to: 2, key: ->(room, floor) { "room_#{room}_#{floor}" }

  def perform(room, floor) = Rails.logger.info("room #{room} on #{floor}")
end
