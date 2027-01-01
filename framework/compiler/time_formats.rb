# frozen_string_literal: true
module Bor
  # time.to_fs(:name) by the format the app has under the name (Time::DATE_FORMATS, or in Rails 8.2
  # ActiveSupport::TimeFormats): a text is strftime's, code is run with the time (`->(time) { (time.to_f * 1000).to_i }`)
  # and gives its to_s. What stands under the name must be the same at each start. Rails' own formats are as before.
  module TimeFormatsOwn
    RAILS_TIME = { short: "%d %b %H:%M", long: "%B %d, %Y %H:%M", db: "%Y-%m-%d %H:%M:%S", number: "%Y%m%d%H%M%S" }.freeze

    def self.format_of(name)
      if defined?(ActiveSupport::TimeFormats) && ActiveSupport::TimeFormats.respond_to?(:lookup)
        ActiveSupport::TimeFormats.lookup(name)
      else
        Time::DATE_FORMATS[name]
      end
    end

    def typed_call(me, n, args, used)
      t = me.type
      if %i[to_fs to_formatted_s].include?(n.name) && %i[time ztime].include?(t) && args.size == 1 && !n.block && (sym = expr(args[0]).lit).is_a?(Symbol)
        f = TimeFormatsOwn.format_of(sym)
        facts.same(["time_format", sym.to_s], "the time format #{sym}")
        if f.is_a?(Proc)
          node, at = @app.lambda_node(f)
          ps = node.parameters.respond_to?(:parameters) ? node.parameters.parameters : nil
          nope("a time format whose code takes #{ps ? "these" : "no"} arguments", n) unless ps && ps.requireds.size == 1 && ps.optionals.empty? && ps.rest.nil? && ps.keywords.empty? && ps.requireds[0].respond_to?(:name)
          vars = closed_over(f, node).merge(ps.requireds[0].name => held(me))
          v = with_ctx({ file: at, mod: @app.module_at(f.source_location) || Object, kind: :module, me: nil }) { scope(vars) { settle(body(node.body)) } }
          return settle(to_text(v))
        end
        # A text of the app's own under a name of Rails' or its own (:db is written in UTC whatever it says).
        return clock(me, f, n) if f.is_a?(String) && sym != :db && RAILS_TIME[sym] != f
      end
      super
    end
  end
  class Facts
    module Asks
      def self.time_format(_app, name)
        f = TimeFormatsOwn.format_of(name.to_sym)
        f.is_a?(Proc) ? "code at #{f.source_location&.join(":")}" : f.inspect
      end
    end
  end
  class Compiler
    prepend TimeFormatsOwn
  end
end
