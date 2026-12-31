# The languages page again, with the language of the page named in every link by default: a page asked for by
# ?lang=fr links to /fr/..., whatever its own address was.
class SpokenController < TonguesController
  private
    def default_url_options = super.merge(front_options)
    def front_options = I18n.locale == I18n.default_locale ? {} : { path_params: { locale: I18n.locale } }
end
