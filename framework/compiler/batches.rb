module Bor
  # What a record belongs to, or has one of, asked of one record of many: `matches.each { |m| m.tournament.name }`. Rails
  # asks once for each unless the page said `includes`, which it may have said in any of many ways. Here the first that
  # is asked asks for its siblings too: every record of its kind this request has read and that has not got its own yet.
  # The answers are the same as one by one; only the number of questions is another.
  #
  # Each owner has a record of its own, as from a query of its own. What was read is kept until something is written
  # (then the next asks again), and only for a GET or a HEAD: a page that changes things asks as it always did.
  module Batches
    MOST = 200
    def batched?(c, key, to, at) = [[c, key], [to, at]].all? { |m, k| cols(m).find { _1.name == k.to_s }&.type == :int }
    def batch_place(c, r) = "b_#{flat(c)}_#{r.name}"
    # What is kept is from before the last write: it is let go.
    def batch_fresh(place)
      @pools["b_wrote"] = "u64"
      ["if cx.b_wrote.len() == 0 { cx.b_wrote.push(cx.w.wrote) }",
       "if cx.b_wrote[0] != cx.w.wrote { cx.b_wrote[0] = cx.w.wrote", "batches_gone(mut cx) }"]
    end
    # The body of "the one record of this association", for the record `me`: key is the column of its own, at the
    # column of the other it is found by. `one`: what is done where siblings are not asked.
    def batch_body(c, r, to, key, at, one)
      unasked = " && #{pool(c)}[k].a_#{r.name}.is_none()" if r.macro == :belongs_to
      place = batch_place(c, r)
      @pools[place] = "(i64, bool, R_#{flat(to)})"
      (@batches ||= {})[place] = true
      mine, theirs = pool(c), pool(to)
      # Two of a has_one for one owner: which of them one query gives is the database's to say, so that one is asked alone.
      ["if cx.rt.method == \"GET\" {", *batch_fresh(place),
       "let .Some(id) = #{mine}[me.to_u64()].c_#{key} else { return .None }",
       "let at: i64 = 0 - 1", "for k in 0..cx.#{place}.len() { if cx.#{place}[k].0 == id { at = k.to_i64()", "break } }",
       "if at < 0 {", "let ids: Vec<i64> = [id]",
       "for k in 0..#{mine}.len() { if ids.len() < #{MOST} && #{mine}[k].saved#{unasked} { if #{mine}[k].c_#{key} is .Some(i) { if !ids.contains(i) { let had = false",
       "for j in 0..cx.#{place}.len() { if cx.#{place}[j].0 == i { had = true",  "break } }", "if !had { ids.push(i) } } } } }",
       "if ids.len() > 1 {",
       "let s = cx.rt.begin()", "cx.rt.add(#{text("#{select(to)} WHERE #{cq(to, at)} IN (")})", "for k in 0..ids.len() { if k > 0 { cx.rt.text.push_str(\", \") }", "cx.rt.text.push_i64(ids[k]) }", "cx.rt.text.push_str(\")\")",
       "let sql = cx.rt.done(s)", "let from = #{theirs}.len()", "let st = cx.rt.sql_once(sql)?", "while cx.rt.step(st)? { let _ = #{model_fn(to, :load)}(mut cx, st)? }", "rt.Sqlite.finish(st)",
       "let till = #{theirs}.len()",
       "for i in ids { let n: u64 = 0", "let found: u64 = 0", "for k in from..till { if #{theirs}[k].c_#{at} == .Some(i) { n += 1", "if n == 1 { found = k } } }",
       "if n < 2 { cx.#{place}.push((i, n == 1, if n == 1 { #{theirs}[found] } else { R_#{flat(to)} {} })) } }",
       "#{theirs}.truncate(from)",
       "for k in 0..cx.#{place}.len() { if cx.#{place}[k].0 == id { at = k.to_i64()", "break } }",
       "} }",
       "if at >= 0 {", "let it = cx.#{place}[at.to_u64()]", "if !it.1 { return .None }",
       "#{theirs}.push(it.2)", "return .Some((#{theirs}.len() - 1).to_u32())", "} }", *one]
    end
    def obj_call(me, n, args, used)
      c = me.type[1]
      name = n.name.to_s
      r = @app.reflection(c, name) if args.empty? && n.block.nil? && !@app.find_def(c, n.name)
      return super unless r && r.macro == :belongs_to && !r.polymorphic? && r.scope.nil? && !r.options[:primary_key] && belongs(c).any? { _1.name == r.name } && batched?(c, r.foreign_key, r.klass.name, "id")
      f = "get_#{flat(c)}_#{name}"
      unless @fns.key?([:model, f])
        out = super
        fn = @fns[[:model, f]] or return out
        return out if fn.empty?
        i = fn.index { _1.start_with?("let x = ") } or return out
        # The record found is the owner's from then on, whichever way it was found.
        g = "sib_#{flat(c)}_#{name}"
        @fns[[:model, g]] = [sig(g, ", me: u32", "Option<u32>"), *batch_body(c, r, r.klass.name, r.foreign_key, "id", ["let q = cx.rt.rel()",
          "q = cx.rt.rel_where(q, #{text("\"#{r.klass.table_name}\".\"id\" = ?")}, [rt.int_bind(#{pool(c)}[me.to_u64()].c_#{r.foreign_key})])", "#{model_fn(r.klass.name, :first, "any")}(mut cx, q)?", "}"])]
        fn[i] = "let x = #{g}(mut cx, me)?"
        fn.reject! { _1 == "let q = cx.rt.rel()" || _1.start_with?("q = cx.rt.rel_where(") }
        return out
      end
      super
    end
    # A has_one with no rule of its own, read again and again from records of one kind.
    def association(me, r, n)
      return super unless r.macro == :has_one && !r.through_reflection? && !r.type && r.scope.nil? && !r.polymorphic? && me.type[0] == :obj
      c, to = me.type[1], r.klass.name
      key = key_of_own(r)
      return super unless @app.tables.key?(r.klass.table_name) && batched?(c, key, to, r.foreign_key) && c == r.active_record.name
      f = "sib_#{flat(c)}_#{r.name}"
      @fns[[:model, f]] ||= [sig(f, ", me: u32", "Option<u32>"), *batch_body(c, r, to, key, r.foreign_key.to_s, ["let q = cx.rt.rel()",
        "q = cx.rt.rel_where(q, #{text("#{cq(to, r.foreign_key)} = ?")}, [rt.int_bind(#{pool(c)}[me.to_u64()].c_#{key})])", "#{model_fn(to, :first, "any")}(mut cx, q)?", "}"])]
      hold("#{f}(mut cx, #{held(me).code})?", [:opt, [:obj, to]])
    end
    def state
      @fns[[:plain, "batches_gone"]] = ["fn batches_gone(mut cx: Cx) {", *@batches.keys.map { "cx.#{_1}.truncate(0)" }, "}"] if @batches&.any?
      fields, fresh, reset, defs = super
      # What one request has read is gone with it: its texts are, too.
      [fields, fresh, reset + [*(@batches || {}).keys, *("b_wrote" if @batches&.any?)].map { "cx.#{_1}.truncate(0)" }, defs]
    end
  end
  class Compiler
    prepend Batches
  end
end
