# The club speaks three languages (config/application.rb). Each has its own rule for one and many (config/locales/plurals.rb): Arabic has six
# forms. A text that a language lacks is read in English.
require "i18n/backend/pluralization"
I18n::Backend::Simple.include(I18n::Backend::Pluralization)
