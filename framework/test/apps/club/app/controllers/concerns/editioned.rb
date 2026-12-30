# The edition a page was made by, for controllers that keep pages.
module Editioned
  private def edition = Edition.for(controller_path)
end
