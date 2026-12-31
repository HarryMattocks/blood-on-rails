# The edition a page was made by, for controllers that keep pages.
module Editioned
  extend ActiveSupport::Concern

  included { helper_method :kept_page?, :countdown }

  # A concern over another: each asks the one below it.
  module Base
    def kept_page? = request.get?
  end
  include Base

  def kept_page? = !params[:fresh].present? && super

  private
    def edition = Edition.for(controller_path)
    # Ends for whole numbers from 0 on; any other goes on until Ruby stops it.
    def countdown(n) = n == 0 ? 0 : countdown(n - 1)
end
