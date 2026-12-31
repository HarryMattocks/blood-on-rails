# A form shown to everyone carries nobody's token.
module FramedHelper
  def for_everyone
    was, @for_everyone = @for_everyone, true
    yield
  ensure
    @for_everyone = was
  end

  private
    def token_tag(token = nil, form_options: {})
      @for_everyone ? "".html_safe : super
    end
end
