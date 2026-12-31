# A form shown to everyone carries nobody's token.
module FramedHelper
  def for_everyone
    was, @for_everyone = @for_everyone, true
    yield
  ensure
    @for_everyone = was
  end

  MARKS = { loud: { box: "loud", label: "sr-only", wide: true }, plain: { box: "plain" }, wide: { box: "wide", icon: nil, wide: 3 } }.freeze
  def marked(look, text)
    mark = MARKS.fetch(look)
    tag.span(text, class: mark[:label], title: mark[:wide], hidden: mark[:wide], data: { box: mark[:box], wide: mark[:wide] }, aria: { label: mark[:label] })
  end
  def money(code) = format("%s%.2f", Rails.application.config_for(:money).fetch(:signs).to_h { |k, v| [ k.to_sym, v ] }.fetch(code), 9.99)

  def read_aloud(html) = Nokogiri::HTML5.fragment(html).text.squish
  def read_quietly(html)
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(".aside, .quiet").each(&:remove)
    fragment.text
  end

  private
    def token_tag(token = nil, form_options: {})
      @for_everyone ? "".html_safe : super
    end
end
