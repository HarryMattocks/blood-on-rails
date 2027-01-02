module Bor
  # Work the app posts to a pool of threads (`POOL.post { ... }`, concurrent-ruby): done here before the answer and not
  # after it.
  #
  # In Rails a thread of the pool runs the block some time after the request, sees what the request committed, and
  # dies alone: an error in it reaches nobody. Here the block is noted where it is posted, with the values it took
  # along, and run at the end of the request, after everything the action and its callbacks did and just before the
  # commit. An error the app raises in it ends that work and nothing else, and what the work had written by then
  # stays, as a thread's statements each stay; a request that fails has its posted work done all the same. Anything
  # that has to be handed over while it runs makes the whole request Rails', since nothing has been answered yet.
  #
  # Only a pool the app keeps in a constant or in a module's own variable, whose class is one of concurrent-ruby's
  # (asked of the app at the build and again at every start), and only `post` with a block: a future, a promise,
  # `value` or `wait` are Rails'. What a thread of the pool does not have, the block must not read: Current, the
  # request, its session, cookies and parameters, and the language the request set. A block of which any part is
  # Rails' makes the action that posts it Rails' where the app is built.
  module Posted
    def static?(v) = v.type == :pool || super
    def show(t) = t == :pool ? "a pool of threads" : super

    def pool_kind?(k) = defined?(Concurrent::ExecutorService) && k.is_a?(Class) && k <= Concurrent::ExecutorService

    # ---------- where the pool is ----------

    def constant(x, n)
      return super unless defined?(Concurrent::ExecutorService) && x.is_a?(Concurrent::ExecutorService)
      name = n.slice.delete_prefix("::")
      facts.same(["pool_class", "constant", name, ""], "the pool #{name} holds")
      V.new(nil, :pool, x.class)
    end
    # A module's own `@pool ||= ...`: the pool the module makes the first time it is asked, known by what the method
    # around that line answers.
    def module_pool(n)
      return nil unless @fn.kind == :module && @fn.mod.is_a?(Module) && @fn.mod.name && @fn.def_node.respond_to?(:name)
      ask = ["pool_class", "memo", @fn.mod.name, @fn.def_node.name.to_s]
      held = @fn.mod.instance_variable_get(n.name)
      # (nothing there yet and no line here that could make one: not a pool's place)
      return nil if held.nil? && !n.is_a?(Prism::InstanceVariableOrWriteNode)
      return nil unless held.nil? || held.is_a?(Concurrent::ExecutorService)
      k = begin Object.const_get(Facts::Asks.pool_class(@app, *ask[1..])) rescue nil end
      return nil unless pool_kind?(k)
      facts.same(ask, "the pool #{@fn.mod.name}.#{@fn.def_node.name} gives")
      V.new(nil, :pool, k)
    end
    def on_instance_variable_read_node(n) = (defined?(Concurrent::ExecutorService) && module_pool(n)) || super
    def on_instance_variable_or_write_node(n) = (defined?(Concurrent::ExecutorService) && module_pool(n)) || super

    # ---------- what is asked of it ----------

    # pool.is_a?(Concurrent::ThreadPoolExecutor): its class is known, and asked again at every start.
    def kind_test(me, k, n) = me.is_a?(V) && me.type == :pool && k.is_a?(Module) ? from_ruby(me.lit <= k) : super

    def pool_call(me, n, args, _used)
      k = me.lit
      case n.name
      when :is_a?, :kind_of?, :instance_of?
        c = args.size == 1 ? expr(args[0]).type : nil
        return nil unless c.is_a?(Array) && c[0] == :class && c[1].is_a?(Module)
        from_ruby(n.name == :instance_of? ? k == c[1] : k <= c[1])
      when :post
        blk = blk_of(n.block)
        nope("`post` on a pool with arguments, or with no block", n) unless blk.is_a?(Blk) && blk.node && args.empty?
        post_later(blk, n)
        from_ruby(true)
      end
    end

    # ---------- the block, as a function of its own ----------

    # The names a block reads from around it, each as what it is now: a value of the program is taken along; a
    # block it was given (`&work`) is taken apart in turn, so that what that one reads comes along too.
    def posted_take(blk, given, n)
      names = taken_along(blk.node).select { blk.ctx[:vars].key?(_1) }
      me = blk.ctx[:me]
      plan = names.to_h do |k|
        v = blk.ctx[:vars][k]
        if v.type == :proc && v.lit.is_a?(Blk) && v.lit.node then [k, [:block, v.lit, posted_take(v.lit, given, n)]]
        elsif v.type == :proc then nope("work posted to a pool that takes #{k} with it, a block with no code of the app's", n)
        elsif static?(v) && v.type != :options && !(v.parts && v.parts[0] == :list) then [k, [:same, v]]
        else
          x = real(v)
          p = :"p#{given.size}_#{k}"
          given[p] = x
          [k, [:given, p, x.type]]
        end
      end
      # Whoever the block was written in (a model's class method: the model, as a query of all its rows) comes along.
      if me && !static?(me)
        x = settle(me)
        p = :"p#{given.size}_self"
        given[p] = x
        plan[:"\0me"] = [:given, p, x.type]
      end
      plan
    end
    # What tells one posted block from another that was written at the same place: the blocks it was handed, and
    # the values it holds that are the same at every call.
    def posted_sign(plan)
      plan.map do |k, how|
        case how[0]
        when :block then [k, how[1].node.object_id, posted_sign(how[2])]
        when :same then [k, how[1].type, how[1].code, [String, Symbol, Numeric, NilClass, TrueClass, FalseClass].any? { how[1].lit.is_a?(_1) } ? how[1].lit : how[1].lit.object_id]
        else [k, how[1]]
        end
      end
    end
    # The block again, inside the function: what it read is what the function was given.
    def posted_block(blk, plan)
      me = plan[:"\0me"] ? V.new("v_#{plan[:"\0me"][1]}", plan[:"\0me"][2]) : blk.ctx[:me]
      vars = plan.reject { |k, _| k == :"\0me" }.to_h do |k, how|
        case how[0]
        when :block then [k, V.new(nil, :proc, posted_block(how[1], how[2]))]
        when :same then [k, how[1]]
        else [k, V.new("v_#{how[1]}", how[2])]
        end
      end
      Blk.new(blk.node, blk.ctx.merge(vars: blk.ctx[:vars].merge(vars), me:, ret: nil), blk.native, blk.lambda, nil)
    end

    def post_later(blk, n)
      given = {}
      plan = posted_take(blk, given, n)
      return if given.values.any? { _1.type == :never }
      types = given.transform_values(&:type)
      where = @fn
      key = [:posted, blk.node.object_id, posted_sign(plan), types, blk.ctx[:kind], blk.ctx[:mod]]
      name = "posted_#{fn_id(key)}"
      # What the block and everything it calls notes is handed up to whoever calls a function: gathered here, apart
      # from what this method has noted so far.
      outer = @fn.deps.dup
      @fn.deps.clear
      begin
        function(key, name, args: types, file: blk.ctx[:file], cls: where.raw_cls, mod: blk.ctx[:mod], kind: blk.ctx[:kind], action: where.raw_action, format: where.format) do
          call_block(posted_block(blk, plan), [])
          NIL
        end
      ensure
        deps = @fn.deps.dup
        @fn.deps.replace(outer.merge(deps))
      end
      # A part that is Rails', or something a thread does not have.
      left = deps.keys.filter_map { |d| d[1] if d.is_a?(Array) && d[0] == :left }
      nope("work posted to a pool, of which a part is Rails' (#{left.first})", n) if left.any?
      bare = deps.keys.filter_map { |d| d[1] if d.is_a?(Array) && d[0] == :threadless }
      nope("work posted to a pool that reads #{bare.first}, which a thread of the pool does not have", n) if bare.any?
      sets = deps.keys.filter_map { |d| d[1] if d.is_a?(Array) && d[0] == :current_set }
      nope("work posted to a pool that sets #{sets.first}, which the next work on that thread would see", n) if sets.any?
      worked = currents.keys.find { |c, a| plain_default(c, a) == :worked_out }
      nope("work posted to a pool, where #{worked[0]}.#{worked[1]} has a default that is worked out", n) if worked
      kinds = types.values
      pool = tuples(kinds + [:bool] * [2 - kinds.size, 0].max)
      codes = given.values.zip(kinds).map { |x, want| coerce(x, want).code } + ["false"] * [2 - kinds.size, 0].max
      id = fn_id(key)
      (@posted ||= {})[id] = [name, kinds, pool]
      emit "#{pool}.push((#{codes.join(", ")}))"
      emit "cx.rt.posted.push((#{id}u32, (#{pool}.len() - 1).to_u32()))"
    end

    # ---------- at the end of the request ----------

    # The default a CurrentAttributes class gives an attribute, as a value: nil where it gives none, :worked_out where
    # it is a proc or anything but a text, a number, a word, true or false.
    def plain_default(c, a)
      d = (Object.const_get(c.to_s).defaults rescue {})[a.to_s.delete("@").to_sym]
      # (an attribute given no default holds a mark of Rails' own that says so)
      return nil if d.nil? || d.instance_of?(Object)
      return :worked_out unless [String, Integer, Float, Symbol, TrueClass, FalseClass].any? { d.is_a?(_1) }
      from_ruby(d) || :worked_out
    end
    # Every attribute of every CurrentAttributes class the program holds: [class name, attribute] => its kind.
    def currents = (@ivars || {}).select { |(c, _), _| (Object.const_get(c.to_s) < ActiveSupport::CurrentAttributes rescue false) }
    # Each in the order it was posted. One that posts more has those run after it.
    def posted_run_fn
      return if (@posted || {}).empty?
      function([:posted_run], "posted_run", file: "posted", kind: :module, mod: Object) do
        emit "let i: u64 = 0"
        emit "while i < cx.rt.posted.len() {"
        emit "let (k, at) = cx.rt.posted[i]"
        emit "i += 1"
        # With Rails behind, the request is one transaction and the work a part of it. Where the program answers
        # alone, each statement stands by itself: then the work is a transaction of its own.
        emit "let mine = if cx.rt.whole { cx.rt.writes()?\nfalse } else { cx.rt.begin_tx()? }"
        # Current as a new thread has it, for the time of the work; the request's own are put back whatever way
        # the work ends.
        held = currents.each_with_index.map do |((c, a), t), j|
          at = "cx.iv_#{flat(c)}_#{a}"
          emit "let cur#{j} = #{at}"
          d = plain_default(c, a)
          emit "#{at} = #{d.nil? ? zero(opt(t)) : coerce(d, opt(t)).code}"
          [at, "cur#{j}"]
        end
        emit "let ok = try {"
        @posted.each_with_index do |(id, (name, kinds, pool)), j|
          emit "#{"else " if j.positive?}if k == #{id} { let a = #{pool}[at.to_u64()]"
          emit "let _ = #{name}(#{["mut cx", *kinds.each_index.map { "a.#{_1}" }].join(", ")})?"
          emit "}"
        end
        emit "true } catch { rt.Raise { .. } => false }"
        held.each { |at, was| emit "#{at} = #{was}" }
        # An error of the app's own ends the work as it ends the thread, and what the work had written by then stays:
        # a thread's statements are each kept as they are made. Anything else is not the app's to raise here, and
        # the request goes to Rails whole.
        emit "if !ok {"
        emit "if cx.rt.jump != 0 || cx.rt.err is .Elsewhere || (cx.rt.app_err == 0 && !(cx.rt.err is .RecordInvalid | .NotFound | .Stale)) { if mine { cx.rt.undo_tx() }\nfail rt.Raise {} }"
        emit "cx.rt.err = .None"
        emit "cx.rt.app_err = 0"
        emit "}"
        emit "if mine { cx.rt.end_tx(true)? }"
        emit "}"
        emit "cx.rt.posted.truncate(0)"
        NIL
      end
    end
    def main_for(main)
      return super if (@posted || {}).empty?
      # (before what lasts between requests is kept again, and before the writes are)
      main = super
      first = main.include?("let _ = kept_commit(mut cx)?\n") ? "let _ = kept_commit(mut cx)?\n" : "cx.rt.keep()?\n"
      main.sub(first) { "let _ = posted_run(mut cx)?\n#{first}" }
    end

    def run
      super do
        @posted = {}
        yield
        posted_run_fn
      end
    end
    # `ActiveRecord::Base.connection_handler.clear_active_connections!(:all)` after such work: a thread gives back the
    # connections it leased. The program has the one it answers with, and leases none.
    def on_call_node(n, used: true)
      return NIL if n.name == :clear_active_connections! && n.receiver.is_a?(Prism::CallNode) && n.receiver.name == :connection_handler && n.block.nil?
      super
    end
    NIL = V.new(".None", :nil).freeze

    # ---------- what a thread of the pool does not have ----------

    def threadless(what) = (note(:threadless, what) if @fn)
    # Current is another matter: what a new thread sees of it is certain. For the time of the work every attribute is
    # what a fresh one has (nothing, or its default), and the request's own come back afterwards (posted_run_fn).
    # What the work itself sets there would be seen by the next work on that thread in Rails: that is Rails'.
    def current_set(k, a, v, n) = (note(:current_set, "#{k.name}.#{a}") if @fn; super)
    def do_request(n, a) = (threadless("the request"); super)
    def do_session(n, a) = (threadless("the session"); super)
    def do_cookies(n, a) = (threadless("cookies"); super)
    def do_params(n, a) = (threadless("the request's parameters"); super)
    def do_flash(n, a) = (threadless("the flash"); super)
    def by_lang(...) = (threadless("the language the request set"); super)
  end
  class Compiler
    prepend Posted
  end
  class Facts
    module Asks
      # The class of a pool the app holds: in a constant, or as the method around a module's `@pool ||= ...` gives it.
      def self.pool_class(_app, how, name, meth)
        x = how == "constant" ? Object.const_get(name) : Object.const_get(name).send(meth)
        x.class.name
      end
    end
  end
end
