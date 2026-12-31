class RoomJob < ApplicationJob
  limits_concurrency to: 2, key: ->(room, floor, things = nil) { "room_#{room}_#{floor}" }

  def perform(room, floor, things = []) = Rails.logger.info("room #{room} on #{floor} with #{things.size}")
end
