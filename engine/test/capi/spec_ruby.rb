# For CRuby's side of spec.sh: our helper counts as ruby-spec's own.
require_relative "spec_helper"
$LOADED_FEATURES << "#{ENV.fetch("BOR_SPECS")}/optional/capi/spec_helper.rb"
