module Bor
  # Links that are worked out from more than a name. Loaded after settings.rb, whose `polymorphic` it stands before.
  module Links
    # polymorphic_path([:admin, record, :chat]): the route named after the words and the record's class, with the
    # record in it. A record that is not saved yet names another route, which is Rails' to find.
    def polymorphic(n, args, full)
      vals, opts = arguments(args)
      v = vals[0]
      return super unless vals.size == 1 && v.parts && v.parts[0] == :list && (opts.keys & %i[action routing_type]).empty?
      go = ->(done, rest) do
        if rest.empty?
          recs = done.grep(V)
          emit "if !#{rec(recs.last)}.saved { fail cx.rt.elsewhere(\"an address for a record that is not saved\") }" if done.last.is_a?(V)
          name = done.map { _1.is_a?(V) ? @app.model(_1.type[1]).model_name.singular_route_key : _1.to_s }.join("_")
          r = route_named(name) or nope("no route named #{name}", n)
          next settle(link_for(r, recs, opts.dup, full:))
        end
        x = rest[0]
        next go.(done + [x.lit], rest.drop(1)) if x.lit.is_a?(Symbol) || x.lit.is_a?(String)
        x = need(settle(x), :to_model)
        next fan(x) { |y| y.type.is_a?(Array) && y.type[0] == :obj ? go.(done + [held(y)], rest.drop(1)) : nope("polymorphic_path of #{show(y.type)}", n) } if any?(x.type)
        nope("polymorphic_path of #{show(x.type)}", n) unless x.type.is_a?(Array) && x.type[0] == :obj
        go.(done + [held(x)], rest.drop(1))
      end
      go.([], v.parts[1])
    end
  end
  class Compiler
    prepend Links
  end
end
