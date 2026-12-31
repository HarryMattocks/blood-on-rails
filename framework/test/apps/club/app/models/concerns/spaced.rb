# How often something comes round. Not every record that is asked has a span of its own.
module Spaced
  def spaced = try(:interval).to_i == 3 || [ try(:slug), try(:title) ].include?("quarterly") ? "quarter" : (try(:nothing_such) || "month")
end
