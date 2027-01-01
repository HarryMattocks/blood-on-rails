module Bor
  # Links that are worked out from more than a name. Loaded after settings.rb, whose `polymorphic` it stands before.
  module Links
    # polymorphic_path([:admin, record, :chat]): the route named after the words and the record's class, with the
    # record in it. A record that is not saved yet names another route, which is Rails' to find.
    def polymorphic(n, args, full)
      vals, opts = arguments(args)
      v = vals[0]
      return super unless vals.size == 1 && v.parts && v.parts[0] == :list && (opts.keys & %i[action routing_type]).empty?
      poly_list(v.parts[1], opts, full, n)
    end
    # link_to [:edit, room]: url_for of a list is polymorphic_path of it, a hash at its end being the options.
    def address(v, full: false)
      return super unless v.is_a?(V) && v.parts && v.parts[0] == :list && v.parts[1].any?
      parts = v.parts[1]
      opts = parts.last.type == :options ? parts.last.lit : nil
      parts = parts[0...-1] if opts
      nope("a link to a list with #{(opts.keys & %i[action routing_type only_path]).join(", ")}") if opts && (opts.keys & %i[action routing_type only_path]).any?
      poly_list(parts, opts || {}, full, nil)
    end
    # The route named after the words and the records' classes, with the records in it (handle_list). Rails leaves out
    # what is nil first (compact), which names another route: Rails' where one is nil. A text in the list is an error
    # of Rails'.
    def poly_list(list, opts, full, n)
      go = ->(done, rest) do
        if rest.empty?
          # Nothing left once nil is left out: Rails' error ("Nil location provided").
          nope("a list for an address with nothing but nil in it", n) if done.empty?
          recs = done.grep(V)
          emit "if !#{rec(recs.last)}.saved { fail cx.rt.elsewhere(\"an address for a record that is not saved\") }" if done.last.is_a?(V)
          name = done.map { _1.is_a?(V) ? @app.model(_1.type[1]).model_name.singular_route_key : _1.to_s }.join("_")
          r = route_named(name) or nope("no route named #{name}", n)
          next settle(link_for(r, recs, opts.dup, full:))
        end
        x = rest[0]
        next go.(done + [x.lit], rest.drop(1)) if x.lit.is_a?(Symbol)
        nope("polymorphic_path with a text in the list", n) if x.lit.is_a?(String) || x.type == :str
        x = settle(x)
        next go.(done, rest.drop(1)) if x.type == :nil
        if opt?(x.type) && !any?(x.type)
          x, y = held(x), tmp
          emit "let .Some(#{y}) = #{x.code} else { fail cx.rt.elsewhere(\"a list for an address with nil in it\") }"
          x = V.new(y, x.type[1])
        end
        x = need(x, :to_model)
        next fan(x) { |y| y.type.is_a?(Array) && y.type[0] == :obj ? go.(done + [held(y)], rest.drop(1)) : nope("polymorphic_path of #{show(y.type)}", n) } if any?(x.type)
        nope("polymorphic_path of #{show(x.type)}", n) unless x.type.is_a?(Array) && x.type[0] == :obj
        go.(done + [held(x)], rest.drop(1))
      end
      go.([], list)
    end
  end
  class Compiler
    prepend Links
  end
end
