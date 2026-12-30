class TidyJob < ApplicationJob
  def perform(id) = Rails.logger.info("tidied #{id}")
end
