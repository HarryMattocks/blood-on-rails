# A page in each of the club's languages. The language is the first part of the address (/fr/tongues), or asked for by
# name (?lang=fr); without either the page is in English. A language the club does not speak is an error.
class TonguesController < ApplicationController
  around_action :in_tongue

  def show
    @count = params[:n].to_i
  end

  private
    # A caller that says it is the club's own reader is let by, whatever browser it says it is.
    def allow_browser(**) = own_reader? ? nil : super
    def own_reader? = request.headers["X-Club-Reader"] == "1"

    def in_tongue(&) = I18n.with_locale(params[:locale].presence || params[:lang].presence || I18n.default_locale, &)
end
