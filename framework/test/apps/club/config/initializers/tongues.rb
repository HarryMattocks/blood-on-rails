# The club speaks three languages (config/application.rb). Each has its own rule for one and many (config/locales/plurals.rb): Arabic has six
# forms. A text that a language lacks is read in English.
require "i18n/backend/pluralization"
I18n::Backend::Simple.include(I18n::Backend::Pluralization)

# A link's plain arguments never fill the language in front of an address: tongue_path("word") is /tongues/word on
# an English page, and the language of the page is recalled on any other.
module FrontLanguage
  def handle_positional_args(controller_options, inner_options, args, result, path_params)
    super(controller_options, inner_options, args, result, path_params - [ :locale ])
  end
end
ActionDispatch::Routing::RouteSet::NamedRouteCollection::UrlHelper.prepend(FrontLanguage)
