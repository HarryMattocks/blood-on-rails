module Bor
  # URI.join(base, other) as URI#merge does it, where other is an address of its own (it is the answer) or a path
  # from the root without "." or ".." in it (the base's scheme and authority with that path, its query and
  # fragment); any other merge is Rails'. URI::HTTP#origin: the scheme, "://" and the authority.
  module UriJoin
    def class_call(me, n, args, used)
      return super unless me.type[1].equal?(URI) && n.name == :join && args.size == 2 && !n.block
      # A text of JSON is the text it is (Rails' where it is not one).
      text_of = ->(x) { v = settle(expr(x)); v = need(v, :join) if opt?(v.type) && json?(v.type[1]); json?(v.type) ? hold("cx.rt.json_str(#{held(v).code})?", :str) : v }
      a, b = held(parsed(text_of.(args[0]), n)), held(parsed(text_of.(args[1]), n))
      r = tmp
      emit "let #{r}: u32 = #{b.code}"
      emit "if !#{upart(b, :scheme)}.is_some() {"
      emit "if !#{upart(a, :scheme)}.is_some() || #{upart(a, :opaque)}.is_some() { fail cx.rt.elsewhere(\"URI.join of an address that is not whole\") }"
      p = tmp
      emit "let #{p}: rt.S = #{upart(b, :path)} ?? rt.S { v: 0 }"
      emit "if #{upart(b, :host)}.is_some() || #{p}.len() == 0 || !cx.rt.start_with(#{p}, #{text("/")}) || cx.rt.dot_segment(#{p}) { fail cx.rt.elsewhere(\"URI.join that Ruby merges path by path\") }"
      x = tmp
      emit "let #{x} = #{uri_pool}[#{a.code}.to_u64()]"
      emit "#{uri_pool}.push((#{x}.0, #{x}.1, #{x}.2, #{x}.3, #{x}.4, #{upart(b, :path)}, Option<rt.S>.None, #{upart(b, :query)}, #{upart(b, :fragment)}))"
      emit "#{r} = (#{uri_pool}.len() - 1).to_u32()"
      emit "}"
      V.new(r, :uri)
    end
    def typed_call(me, n, args, used)
      return super unless bare(me.type) == :uri && %i[origin authority].include?(n.name) && args.empty?
      me = held(need(me, n.name))
      kind = upart(me, :kind)
      emit "if #{kind} < 1 { fail cx.rt.elsewhere(\"#{n.name} of an address that is not http or https\") }"
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      emit "if #{upart(me, :scheme)} is .Some(s) { cx.rt.add(s) }\ncx.rt.add(#{text("://")})" if n.name == :origin
      emit "if #{upart(me, :host)} is .Some(h) { cx.rt.add(h) }"
      emit "if #{upart(me, :port)} is .Some(p) { if !((#{kind} == 1 && p == 80) || (#{kind} == 2 && p == 443)) { cx.rt.text.push_byte(':')\ncx.rt.add_int(p) } }"
      hold("cx.rt.done(#{at})", :str)
    end
  end
  class Compiler
    prepend UriJoin
  end
end
