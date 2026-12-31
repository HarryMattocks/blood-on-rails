# The edition a page was made by, for controllers that keep pages.
module Editioned
  extend ActiveSupport::Concern

  included { helper_method :kept_page?, :countdown }

  # Which query words a page would show the same without: a word, a list, or a rule asked of the whole query.
  RULES = { "view" => "grid", "tone" => %w[plain soft], "sort" => ->(query) { query["q"].blank? && kept_page? } }.freeze

  # A concern over another: each asks the one below it.
  module Base
    def kept_page? = request.get?
  end
  include Base

  def kept_page? = !params[:fresh].present? && super

  private
    def edition = Edition.for(controller_path)
    def needless?(key, query)
      rule = RULES[key]
      case rule
      when Proc then instance_exec(query, &rule)
      when Array then rule.include?(query[key].to_s)
      when String then query[key].to_s == rule
      else false
      end
    end
    # Ends for whole numbers from 0 on; any other goes on until Ruby stops it.
    def countdown(n) = n == 0 ? 0 : countdown(n - 1)
end
