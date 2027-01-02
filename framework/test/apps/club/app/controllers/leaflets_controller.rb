# The house's leaflets, for anybody. One of them is about cookies, and its action bears the name of Rails' own
# `cookies`: whoever asks for the jar in this controller is given that page instead.
class LeafletsController < ActionController::Base
  include Authentication
  include Named
  allow_unauthenticated_access only: %i[cookies jar hours]

  def cookies
    render plain: "One cookie is kept, for the door.\n"
  end

  # Asks for the jar by name, and so shows the leaflet.
  def jar = cookies

  def hours
    @leaflet = "hours"
    render plain: "Open from nine (#{named_record}, #{named_by_action.inspect}).\n"
  end

  # For members: the door reads the jar (the concern's own lines, which other controllers share).
  def members
    render plain: "Members only.\n"
  end
end
