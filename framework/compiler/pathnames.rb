module Bor
  # Pathname(text) joined with `+` (or `/`, join) as Pathname#+ joins: a path that begins with a stroke is the whole
  # of what is joined; any other is Rails' (Ruby cleans the path as it goes). ActionCable.server.config.mount_path is
  # where the app mounts its cable, as it is when the app has started.
  module Pathnames
    def blood(t) = t == :pathname ? "rt.S" : super
    def zero(t) = t == :pathname ? zero(:str) : super
    def show(t) = t == :pathname ? "a Pathname" : super
    def ruby_kind(t) = t == :pathname ? [Pathname] : super
    def free_call(n, args, used)
      if n.receiver.nil? && n.name == :Pathname && args.size == 1 && !n.block && !@fn.vars.key?(:Pathname)
        v = need(settle(expr(args[0])), :Pathname)
        nope("Pathname of #{show(v.type)}", n) unless %i[str safe].include?(v.type)
        return V.new(v.code, :pathname, v.lit)
      end
      super
    end
    def class_call(me, n, args, used)
      if me.type[1] == File && n.name == :join && !n.block
        vals = args.map { |a| v = need(settle(expr(a)), :join); %i[str safe].include?(v.type) ? v : nope("File.join of #{show(v.type)}", a) }
        return from_ruby(File.join(*vals.map(&:lit))) if vals.all? { _1.lit.is_a?(String) }
        return hold("cx.rt.file_join([#{vals.map { held(_1).code }.join(", ")}])", :str)
      end
      super
    end
    def on_call_node(n, *rest, **kw)
      if n.name == :mount_path && !n.arguments && n.receiver&.slice == "ActionCable.server.config" && defined?(ActionCable)
        facts.same(["cable"], "where Action Cable is")
        return from_ruby(ActionCable.server.config.mount_path)
      end
      super(n, *rest, **kw)
    end
    def pathname_call(me, n, args, used)
      case n.name
      when :+, :/, :join
        nope("`#{n.name}` of a Pathname with #{args.size} arguments", n) unless args.size == 1
        b = settle(expr(args[0]))
        right = b.lit.is_a?(String) ? b.lit : nil
        nope("a Pathname joined with one that is worked out", n) unless right && %i[str safe pathname].include?(b.type)
        nope("a Pathname joined with #{right.inspect}, which Ruby cleans first", n) unless right.start_with?("/") && Pathname(right).cleanpath.to_s == right
        V.new(text(right), :pathname, right)
      when :to_s, :to_path then V.new(me.code, :str, me.lit)
      else nope("`#{n.name}` on a Pathname", n)
      end
    end
    # Where a text is wanted (a tag's attribute), a Pathname is its path.
    def as_text(v) = v.type == :pathname ? V.new(v.code, :str, v.lit) : super
  end
  class Compiler
    prepend Pathnames
  end
end
