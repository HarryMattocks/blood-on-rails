require "digest"
module Bor
  # Stores in memory of the app's own: `STORE = ActiveSupport::Cache::MemoryStore.new(...)` in a constant, or one a
  # module holds in an attribute (`mattr_accessor :store, default: ...`). Each is a store of the program's own beside
  # Rails.cache (runtime/cache.blood): Ruby's is in its process, this one in the program, and neither sees the other,
  # as two processes of Rails do not. What such an attribute holds that is plain (true, a number, a text) is what it
  # was when the app started, and must be the same at every start.
  module Stores
    NIL = V.new(".None", :nil).freeze
    def mem?(t) = t.is_a?(Array) && t[0] == :mem_store
    def show(t) = mem?(t) ? "a store in memory of the app's own" : t == :held_lock ? "a lock" : row?(t) ? "the columns of a #{t[1]}" : rows?(t) ? "the columns of #{t[1]} records" : t == :row_json ? "records' columns as JSON, which this program does not keep" : super
    # (The cookie jar handed to a method of the app is the jar there too: nothing of the program stands for it.)
    def static?(v) = mem?(v.type) || v.type == :cookies || v.type == :lock_list || super
    # A lock is a thing with nothing in it: an object may keep one under a name (@lock = Mutex.new).
    # (blood and zero for it are with those of the rows, below.)

    # A Concurrent::Map a constant or a module holds is the same thing to a page: what the process has worked out
    # and keeps under a key. It lets nothing go by itself; a process that starts again has it empty, and so may this.
    def held_map?(x) = defined?(Concurrent::Map) && x.instance_of?(Concurrent::Map)
    # A map that only ever holds what its key alone works out is kept over a request Rails answered (Rt.own_steady_of);
    # every other store is forgotten then, since Rails may have changed its own. It is such a map when every place
    # in the app's source that names it either only asks what is there, or is compute_if_absent or fetch_or_store
    # with a block, in a method of a module, where the filling is steady given its key (settings.rb: the key says all
    # that the block hangs on, and the block reads nothing else but the code). One that is written by hand, deleted
    # from, cleared, gone through or handed on is not.
    MAP_ASKS = %i[[] get key? size length empty? any?].to_h { [_1, true] }.freeze
    MAP_FILLS = %i[compute_if_absent fetch_or_store].to_h { [_1, true] }.freeze
    def steady_map?(x)
      (@steady_maps ||= {}.compare_by_identity).fetch(x) { @steady_maps[x] = steady_map_in_source?(x) }
    end
    def steady_map_in_source?(x)
      files = Dir[File.join(@app.dir, "{app,lib,config}/**/*.rb")]
      # (where the source names it: the one constant of the app's own that is this map)
      names = []
      named = lambda do |node, nest|
        nest += [node.constant_path.slice] if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
        names << [(Object.const_get(nest.join("::")) rescue nil), node.name] if node.is_a?(Prism::ConstantWriteNode) && ((Object.const_get([*nest, node.name].join("::")) rescue nil)).equal?(x)
        node.compact_child_nodes.each { named[_1, nest] }
      end
      files.each { |f| named[Prism.parse_file(f).value, []] if File.read(f).include?("Concurrent::Map") }
      return false unless names.size == 1 && names[0][0].is_a?(Module)
      short = names[0][1].to_s
      found = 0
      ok = true
      walk = lambda do |node, nest, meth, parent|
        return unless ok && node
        case node
        when Prism::ModuleNode, Prism::ClassNode
          inner = nest + [node.constant_path.slice]
          return node.body&.compact_child_nodes&.each { walk[_1, inner, nil, node] }
        when Prism::DefNode
          return node.compact_child_nodes.each { walk[_1, nest, node, node] }
        when Prism::ConstantWriteNode
          # (another module's constant of the same name is another thing)
          found += 1 if node.name.to_s == short && (nest.join("::").then { (Object.const_get(_1) rescue nil) }).equal?(names[0][0])
        when Prism::ConstantReadNode, Prism::ConstantPathNode
          if node.slice.split("::").last == short
            mine = nest.size.downto(0).filter_map { |i| (Object.const_get([*nest[0, i], node.slice.delete_prefix("::")].join("::")) rescue nil) }.first
            if mine.equal?(x)
              found += 1
              use = parent.is_a?(Prism::CallNode) && parent.receiver.equal?(node) ? parent : nil
              if use && MAP_ASKS[use.name] && !use.block then nil
              elsif use && MAP_FILLS[use.name] && use.block.is_a?(Prism::BlockNode) && meth && meth.receiver.is_a?(Prism::SelfNode)
                mod = (Object.const_get(nest.join("::")) rescue nil)
                # (the filling itself is judged, not the method around it: what the method works out before is in the key)
                d = mod.is_a?(Module) ? @app.find_def(mod, meth.name, singleton: true) : nil
                ok = false unless d && Steady.new(@app).send(:look, use, mod, d).nil?
              else ok = false end
            elsif mine.nil? then ok = false end
          end
          return if node.is_a?(Prism::ConstantReadNode)
        end
        node.compact_child_nodes.each { walk[_1, nest, meth, node] }
      end
      files.each do |f|
        next unless File.read(f).include?(short)
        walk[Prism.parse_file(f).value, [], nil, nil]
      end
      ok && found > 1
    end
    # One store is one thing however it is named where it is used (TRIED in its module, Turnstile::TRIED outside):
    # it has one number, and is told of by the name it was first met under.
    def mem_id(x, where) = (@mem_stores ||= {}.compare_by_identity)[x] ||= [@mem_stores.size + 1, where]
    # `counting`: asked for by a rate limit, which only ever adds to a count of its own in it.
    def mem_store(x, where, n = nil, there: true, counting: false)
      if held_map?(x)
        id, where = mem_id(x, where)
        held_fact(where, there)
        (@mem_steady ||= {})[id] = true if steady_map?(x)
        return V.new("0", [:mem_store, id, :map])
      end
      return nil unless x.instance_of?(ActiveSupport::Cache::MemoryStore)
      o = x.options.to_h
      odd = o.select { |k, v| !v.nil? && !%i[size compress compress_threshold cache_version max_prune_time].include?(k) && !(k == :coder && v.nil?) }
      nope("a store in memory with #{odd.keys.join(", ")} of its own", n) unless odd.empty? || odd.keys == [:coder]
      # What it keeps, and so what it counts and what it lets go, is as MemoryStore keeps it: uncompressed.
      nope("a store in memory that compresses what it keeps", n) if o[:compress]
      id, where = mem_id(x, where)
      held_fact(where, there)
      # Its size is kept: what would take it past that empties it first (Rt.own_room).
      (@mem_limits ||= {})[id] = x.instance_variable_get(:@max_size).to_i
      (@mem_prune ||= {})[id] = x.instance_variable_get(:@max_prune_time).to_f
      (counting ? (@mem_counts ||= {}) : (@mem_plain ||= {}))[id] = true
      V.new("0", [:mem_store, id])
    end
    # What the place holds is checked at each start: the same as at the build (`there` true); or, for a module's own
    # @x, the same or nothing yet (:maybe), since a module may make its store when first asked and the build may
    # have asked already.
    def held_fact(where, there)
      return unless there
      return facts.same(["held", where], "what #{where} holds") unless there == :maybe
      facts.same(["held_if_there", where, Facts::Asks.held(@app, where).inspect], "what #{where} holds, once it holds anything")
    end
    # 64.megabytes where the number is worked out: Active Support's sizes in bytes.
    BYTES = { byte: 1, bytes: 1, kilobyte: 1 << 10, kilobytes: 1 << 10, megabyte: 1 << 20, megabytes: 1 << 20, gigabyte: 1 << 30, gigabytes: 1 << 30,
              terabyte: 1 << 40, terabytes: 1 << 40 }.freeze
    def int_call(me, n, args, used)
      if (k = BYTES[n.name]) && args.empty? && !n.block
        return V.new((me.lit * k).to_s, :int, me.lit * k) if me.lit.is_a?(Integer)
        r = tmp
        # Past what 64 bits hold, Ruby goes on with a big number.
        emit "if #{me.code} > #{(2**63 - 1) / k} || #{me.code} < 0 - #{(2**63 - 1) / k} { fail cx.rt.elsewhere(\"a size past 64 bits\") }" if k > 1
        emit "let #{r}: i64 = #{me.code} * #{k}"
        return V.new(r, :int)
      end
      super
    end
    # The sizes of the stores, set at the start (they are among what each holds, which is the same there).
    # A store that nothing but rate limits use holds counts of the requests this process answered, as a Rails
    # process holds its own: a request Rails answered has counted in Rails' memory and changed nothing here, so the
    # counts are kept over it. (Emptied, a limit would start again at every request handed over.)
    def counted_only = (@mem_counts || {}).keys - (@mem_plain || {}).keys
    def learned
      sizes = (@mem_limits || {}).map { |id, bytes| "cx.rt.own_limit_of(#{id}, #{bytes})" } + (@mem_prune || {}).map { |id, t| "cx.rt.own_prune_time_of(#{id}, #{t})" } + ((@mem_steady || {}).keys | counted_only).map { "cx.rt.own_steady_of(#{_1})" }
      return super if sizes.empty?
      super.sub("\ncx.facts.on = true\n") { "\n#{sizes.join("\n")}\ncx.facts.on = true\n" }
    end
    def constant(x, n)
      return V.new("0", :held_lock) if lock?(x)
      return super unless x.instance_of?(ActiveSupport::Cache::MemoryStore) || held_map?(x)
      mem_store(x, "constant #{n.slice.delete_prefix("::")}", n) || super
    end
    # A module's own @store: a store in memory, a map or a lock that is there when the app starts (`@store = ...` as
    # the file is read), or that the module makes the first time it is asked (`@store ||= MemoryStore.new(...)`,
    # nothing yet at the start). Either way it is one store for the life of the process, only ever filled.
    def module_store(mod, name, n)
      x = mod.instance_variable_get(name)
      where = "#{mod.name}#{name}"
      # One the module makes when first asked may or may not be there yet, here as at any start (the build may have
      # asked already): nothing of it is checked at the start, the line itself makes it.
      made = store_made_in(mod, name)
      return mem_store(x, where, n, there: made.nil? && :maybe) if x.instance_of?(ActiveSupport::Cache::MemoryStore) || held_map?(x)
      return V.new("0", :held_lock) if lock?(x)
      return nil unless x.nil? && made
      mem_store(made, where, n, there: false)
    end
    # The store `@name ||= ...` makes in the module's own file, made here once to know its size: only where the file
    # has one such line for the name, and what it is given is numbers and names written out.
    def store_made_in(mod, name)
      (@stores_made ||= {}).fetch([mod, name]) do
        @stores_made[[mod, name]] = begin
          file = mod.name && Object.const_source_location(mod.name)&.first
          found = []
          plain = lambda do |x|
            case x
            when Prism::IntegerNode, Prism::SymbolNode, Prism::TrueNode, Prism::FalseNode, Prism::NilNode then true
            when Prism::KeywordHashNode then x.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && plain.(_1.value) }
            when Prism::CallNode then x.receiver.is_a?(Prism::IntegerNode) && x.arguments.nil? && x.block.nil? && (BYTES.key?(x.name) || %i[second seconds minute minutes hour hours day days].include?(x.name))
            else false
            end
          end
          walk = lambda do |x|
            if x.is_a?(Prism::InstanceVariableOrWriteNode) && x.name == name && (v = x.value).is_a?(Prism::CallNode) && v.name == :new && v.block.nil? &&
               %w[ActiveSupport::Cache::MemoryStore Concurrent::Map].include?(v.receiver&.slice.to_s.delete_prefix("::")) && (v.arguments&.arguments || []).all?(&plain)
              found << v
            end
            x.compact_child_nodes.each(&walk)
          end
          walk.(Prism.parse_file(file).value) if file && Bor.there?(file)
          found.size == 1 ? eval(found[0].slice, TOPLEVEL_BINDING.dup) : nil
        rescue StandardError, SyntaxError
          nil
        end
      end
    end
    def on_instance_variable_read_node(n)
      if @fn.kind == :module && @fn.mod.is_a?(Module) && @fn.mod.name && (v = module_store(@fn.mod, n.name, n)) then return v end
      super
    end
    def on_instance_variable_or_write_node(n)
      # `||=` never gives it another: the store that is there, or the one this line makes, is the one.
      if @fn.kind == :module && @fn.mod.is_a?(Module) && @fn.mod.name && (v = module_store(@fn.mod, n.name, n)) then return v end
      super
    end
    # A reader made by mattr_accessor or cattr_accessor, asked of the module itself.
    def held_by(mod, name)
      return nil unless name.to_s.match?(/\A[a-z_]\w*\z/) && mod.is_a?(Module) && App.name_of(mod) && mod.class_variable_defined?(:"@@#{name}") && mod.respond_to?(name)
      # Rails says such a reader was written where the attribute is declared.
      file, line = mod.method(name).source_location
      made = file.to_s.end_with?("active_support/core_ext/module/attribute_accessors.rb") ||
             (file && Bor.there?(file) && Bor.lines_of(file)[line.to_i - 1].to_s.match?(/\b[mc]attr_(?:accessor|reader)\b.*:#{name}\b/))
      return nil unless made
      [mod.class_variable_get(:"@@#{name}")]
    end
    def held_value(mod, name, n)
      got = held_by(mod, name) or return nil
      x = got[0]
      where = "#{mod.name}.#{name}"
      return mem_store(x, where, n) if x.instance_of?(ActiveSupport::Cache::MemoryStore) || held_map?(x)
      return V.new("0", :held_lock) if lock?(x)
      return nil unless [TrueClass, FalseClass, NilClass, Integer, String, Symbol].any? { x.is_a?(_1) }
      facts.same(["held", where], "what #{where} holds")
      from_ruby(x)
    end
    # An attribute the app sets while serving is kept (kept.rb), not taken as it was at the start.
    def mattr_kept(mod, name, args, n)
      return nil unless mod.is_a?(Module) && !n.block
      base = name.to_s.delete_suffix("=")
      return nil unless (got = held_by(mod, base)) && @app.sets?(base.to_sym)
      # A store in memory, a map or a lock it holds from the start is read as the process's own, whoever sets the
      # attribute elsewhere (a test, a console): only giving it another while serving is refused.
      x = got[0]
      return nil if args.empty? && (x.instance_of?(ActiveSupport::Cache::MemoryStore) || held_map?(x) || lock?(x))
      return mattr_write(mod, base, args[0], n) if name.end_with?("=") && args.size == 1
      return mattr_read(mod, base, n) if args.empty?
      nil
    end
    # One of the app's own stores in memory (@cache_at) needs nothing of Rails.cache: whatever keeps that, its keys are
    # told apart from Rails.cache's (Rt.cache_own).
    def cache_kept?(n = nil) = @cache_at ? true : super
    def cache_ready
      return super unless @cache_at
      return super if Cached::STORES.key?(cache_store["kind"])
    end
    # ActiveSupport::Cache.expand_cache_key(key): the key's name as a store names it (cache_name), with RAILS_CACHE_ID
    # or RAILS_APP_VERSION and a stroke in front where the server has one.
    def expanded_cache_key(arg, n)
      v = settle(expr(arg))
      name = v.type == :nil ? from_ruby("") : held(settle(cache_name(v, n)))
      a, b = env("RAILS_CACHE_ID", nil), env("RAILS_APP_VERSION", nil)
      id, t, at = tmp, tmp, tmp
      emit "let #{id}: Option<rt.S> = match #{a.code} { .Some(x) => .Some(x), .None => #{b.code} }"
      emit "let #{t} = { let #{at} = cx.rt.begin()\nif #{id} is .Some(x) { cx.rt.add(x)\ncx.rt.add(#{text("/")}) }\ncx.rt.add(#{name.code})\ncx.rt.done(#{at}) }"
      V.new(t, :str)
    end
    # ActiveSupport::JSON.encode of records' columns, [[record.class.name, record.attributes_before_type_cast], ...]:
    # a snapshot that the app keeps in a store of its own (as Campfire's RecordCache does). A store may lose anything
    # at any time, and a record read again from the database is what the snapshot would make of it, so here it is
    # never kept: the value is held as nothing to read, and its write into such a store is left out (snapshot_dropped?).
    # Anything else asked of it is refused.
    def snapshot_of_rows?(v)
      t = v.parts && v.parts[0] == :list ? nil : real_type(v)
      return false unless arr?(t) && tup?(t[1]) && t[1][1].size == 2
      name, cols = t[1][1]
      (kinds_of(name) - %i[str nil]).empty? && kinds_of(cols).all? { row?(_1) || _1 == :nil } && kinds_of(cols).any? { row?(_1) }
    end
    # `store.write(key, snapshot) if snapshot.bytesize <= MAX`: the write of such a snapshot into one of the app's own
    # stores, under a condition that does nothing of itself, is left out whole.
    PURE = %i[bytesize size length <= < >= > == != ! nil? present? blank?].freeze
    def pure_test?(x)
      case x
      when Prism::LocalVariableReadNode, Prism::ConstantReadNode, Prism::ConstantPathNode, Prism::IntegerNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode then true
      when Prism::AndNode, Prism::OrNode then pure_test?(x.left) && pure_test?(x.right)
      when Prism::ParenthesesNode then x.body.is_a?(Prism::StatementsNode) && x.body.body.all? { pure_test?(_1) }
      when Prism::CallNode then PURE.include?(x.name) && !x.block && (x.receiver.nil? || pure_test?(x.receiver)) && (x.arguments&.arguments || []).all? { pure_test?(_1) }
      else false
      end
    end
    def snapshot_dropped?(n)
      return false unless n.is_a?(Prism::IfNode) && n.subsequent.nil? && n.statements&.body&.size == 1 && pure_test?(n.predicate)
      w = n.statements.body[0]
      return false unless w.is_a?(Prism::CallNode) && w.name == :write && w.receiver && w.arguments&.arguments&.size == 2 && !w.block
      val = w.arguments.arguments[1]
      return false unless val.is_a?(Prism::LocalVariableReadNode) && (t = @fn.vars[val.name]&.type) && kinds_of(t).include?(:row_json)
      # The statement before it gave the name the snapshot: there the name holds nothing else.
      return false unless just_encoded?(n, val.name)
      _, store = lines { settle(expr(w.receiver)) }
      mem?(store.type) && store.type[2].nil?
    end
    def just_encoded?(n, name)
      found = nil
      walk = lambda do |x|
        return if found || !x.respond_to?(:compact_child_nodes)
        if x.is_a?(Prism::StatementsNode) && (i = x.body.index { _1.equal?(n) })
          found = i.positive? ? x.body[i - 1] : false
          return
        end
        x.compact_child_nodes.each(&walk)
      end
      walk.(@fn.def_node)
      found.is_a?(Prism::LocalVariableWriteNode) && found.name == name && found.value.is_a?(Prism::CallNode) &&
        %i[encode dump].include?(found.value.name) && found.value.receiver&.slice&.delete_prefix("::") == "ActiveSupport::JSON"
    end
    def on_if_node(n, used: true)
      return NIL if snapshot_dropped?(n)
      super
    end
    def class_call(me, n, args, used)
      if me.type[1].equal?(ActiveSupport::JSON) && %i[encode dump].include?(n.name) && args.size == 1 && !n.block
        code, v = lines { settle(expr(args[0])) }
        splice(code)
        return V.new("0", :row_json) if snapshot_of_rows?(v)
        # Anything else as to_json writes it (a record or a query as a whole is Rails').
        nope("ActiveSupport::JSON.#{n.name} of #{show(v.type)}", n) if v.type.is_a?(Array) && %i[obj rel class].include?(v.type[0])
        return V.new(capture { json(v.type == :options ? v : real(v)) }.code, :str)
      end
      if (made = instantiated(me, n, args)) then return made end
      return expanded_cache_key(args[0], n) if me.type[1].equal?(ActiveSupport::Cache) && n.name == :expand_cache_key && args.size == 1 && !n.block
      if (v = mattr_kept(me.type[1], n.name, args, n)) then return v end
      return V.new("0", :held_lock) if n.name == :new && args.empty? && !n.block && [Thread::Mutex, (Monitor if defined?(Monitor))].compact.include?(me.type[1])
      if args.empty? && !n.block && me.type[1].is_a?(Module) && (v = held_value(me.type[1], n.name, n)) then return v end
      super
    end
    def free_call(n, args, used)
      if n.receiver.nil? && !@fn.vars.key?(n.name) && %i[module object].include?(@fn.kind) && (v = mattr_kept(@fn.mod, n.name, args, n))
        return v
      end
      if n.receiver.nil? && args.empty? && !n.block && !@fn.vars.key?(n.name) && @fn.mod.is_a?(Module) && %i[module object].include?(@fn.kind) && (v = held_value(@fn.mod, n.name, n))
        return v
      end
      super
    end
    # `self.store`, where a local has the same name.
    def on_call_node(n, used: true)
      mine = n.receiver.is_a?(Prism::SelfNode) && n.arguments.nil? && n.block.nil? && @fn.mod.is_a?(Module) && %i[module object].include?(@fn.kind) && !(@fn.kind == :object && @fn.me)
      (mine && held_value(@fn.mod, n.name, n)) || super
    end
    def own(n, args)
      if n.receiver.nil? && args.empty? && !n.block && !@fn.vars.key?(n.name) && @fn.mod.is_a?(Module) && (v = held_value(@fn.mod, n.name, n)) then return v end
      super
    end
    # records.map(&:attributes_before_type_cast), kept in such a store and made records again with
    # Model.instantiate: what a store holds of a record is its columns as the database gave them. Here the records are
    # read each time and stand for themselves: a store may be empty at any read, and a record made again from its own
    # columns is the record.
    def rows?(t) = t.is_a?(Array) && t[0] == :attr_rows
    # One record's columns (record.attributes_before_type_cast), for a pair or a list of one's own making:
    #   [ t.attributes_before_type_cast, t.profile&.attributes_before_type_cast ]  ...  Model.instantiate(t_attrs)
    # As with the list form, the record stands for its columns, and made a record again it is that record.
    def row?(t) = t.is_a?(Array) && t[0] == :attr_row
    def blood(t) = rows?(t) ? blood([:arr, [:obj, t[1]]]) : row?(t) ? blood([:obj, t[1]]) : t == :held_lock || t == :row_json ? "i64" : super
    def zero(t) = rows?(t) ? zero([:arr, [:obj, t[1]]]) : row?(t) ? zero([:obj, t[1]]) : t == :held_lock || t == :row_json ? zero(:int) : super
    def unitable?(t) = row?(t) || t == :row_json || super
    def instantiated(me, n, args)
      k = me.type[1]
      if n.name == :instantiate && args.size == 1 && n.block.nil? && k.is_a?(Class) && defined?(ActiveRecord::Base) && k < ActiveRecord::Base
        code, x = lines { settle(expr(args[0])) }
        if row?(x.type) && x.type[1].to_s == k.name
          splice(code)
          return V.new(x.code, [:obj, x.type[1]])
        end
        # Columns that may be nothing (attrs && Model.instantiate(attrs)): with nothing Ruby raises, and so it is here.
        if opt?(x.type) && row?(x.type[1]) && x.type[1][1].to_s == k.name
          splice(code)
          x = held(x)
          got = tmp
          emit "let .Some(#{got}) = #{x.code} else { fail cx.rt.nil_at(\"instantiate\", #{q(where_now)}) }"
          return V.new(got, [:obj, x.type[1][1]])
        end
      end
      nil
    end
    def as_rows(me, n, args)
      t = real_type(me)
      if arr?(t) && t[1].is_a?(Array) && t[1][0] == :obj && n.name == :map && args.empty? && n.block.is_a?(Prism::BlockArgumentNode) &&
         n.block.expression.is_a?(Prism::SymbolNode) && n.block.expression.unescaped == "attributes_before_type_cast"
        me = held(settle(real(me)))
        return V.new(me.code, [:attr_rows, t[1][1]])
      end
      return nil unless rows?(me.type)
      b = n.block
      c = b.is_a?(Prism::BlockNode) && b.body.is_a?(Prism::StatementsNode) && b.body.body.size == 1 ? b.body.body[0] : nil
      name = b.is_a?(Prism::BlockNode) ? (b.parameters.is_a?(Prism::NumberedParametersNode) ? :_1 : b.parameters.is_a?(Prism::ItParametersNode) ? :it : b.parameters&.parameters&.requireds&.first&.then { _1.respond_to?(:name) ? _1.name : nil }) : nil
      one = c.is_a?(Prism::CallNode) && c.name == :instantiate && c.receiver && c.arguments&.arguments&.size == 1 ? c.arguments.arguments[0] : nil
      mine = one && (one.is_a?(Prism::ItLocalVariableReadNode) ? name == :it : one.is_a?(Prism::LocalVariableReadNode) && one.name == name)
      nope("`#{n.name}` on the columns of #{me.type[1]} records", n) unless n.name == :map && args.empty? && mine
      k = expr(c.receiver)
      named = k.type.is_a?(Array) ? (k.type[1].respond_to?(:name) ? k.type[1].name : k.type[1].to_s) : nil
      nope("instantiate on #{show(k.type)} (#{k.type.inspect[0, 60]}) for the columns of #{me.type[1]}", n) unless named == me.type[1].to_s
      V.new(me.code, [:arr, [:obj, me.type[1]]])
    end
    def typed_call(me, n, args, used)
      return lock_list_call(me, n, args) if me.type == :lock_list
      return lock_call(me, n, args) if me.type == :held_lock
      if n.name == :attributes_before_type_cast && args.empty? && n.block.nil? && me.type.is_a?(Array) && me.type[0] == :obj
        me = held(settle(me))
        return V.new(me.code, [:attr_row, me.type[1]])
      end
      if (n.name == :map && (r = as_rows(me, n, args))) then return r end
      if mem?(me.type)
        if n.name == :is_a? && args.size == 1
          k = expr(args[0])
          return V.new((k.type.is_a?(Array) && k.type[0] == :class && (ActiveSupport::Cache::MemoryStore <= k.type[1]) == true).to_s, :bool) if k.type.is_a?(Array) && k.type[0] == :class
        end
        if me.type[2] == :map
          # compute_if_absent(key) { ... }, map[key], map[key] = value, key?, delete: as fetch, read, write, exist?, delete.
          as = { compute_if_absent: :fetch, fetch_or_store: :fetch, :[] => :read, get: :read, :[]= => :write, put: :write, key?: :exist?, delete: :delete }[n.name]
          # How many it holds, as the request sees it.
          if %i[size length empty? any?].include?(n.name) && args.empty? && !n.block
            count = hold("cx.rt.cache_count(#{me.type[1]})", :int)
            return n.name == :empty? ? V.new("(#{count.code} == 0)", :bool) : n.name == :any? ? V.new("(#{count.code} > 0)", :bool) : count
          end
          as = nil if (as == :fetch && !(n.block && args.size == 1)) || (as == :read && args.size != 1) || (as == :write && args.size != 2) || (%i[exist? delete].include?(as) && args.size != 1)
          nope("`#{n.name}` on a Concurrent::Map the process keeps", n) unless as
          n = Hashes::Rewritten.new(n, args, n.block, as)
        end
        nope("`#{n.name}` on #{show(me.type)}", n) unless %i[read read_multi exist? write delete fetch increment decrement].include?(n.name)
        was, @cache_at = @cache_at, me.type[1]
        begin
          return rails_cache_call(me, n, args, used)
        ensure
          @cache_at = was
        end
      end
      if me.type == :rails_cache && n.name == :is_a? && args.size == 1 && (k = expr(args[0])).type.is_a?(Array) && k.type[0] == :class
        kinds = { "solid" => "SolidCache::Store", "memory" => "ActiveSupport::Cache::MemoryStore", "null" => "ActiveSupport::Cache::NullStore" }
        mine = kinds[cache_store["kind"]] or nope("is_a? of Rails.cache, kept by #{cache_store["class"]}", n)
        c = (Object.const_get(mine) rescue nil) or nope("is_a? of Rails.cache", n)
        return V.new(((c <= k.type[1]) == true).to_s, :bool)
      end
      super
    end
    # A key that is a list made while the program runs: its things with strokes between, as Rails joins them.
    def cache_part(v, n, inside)
      v = settle(v)
      return super unless arr?(v.type) && %i[str sym int].include?(v.type[1])
      first, at = tmp, tmp
      emit "let #{first} = true"
      emit "let #{at} = cx.rt.begin()"
      walk(held(v)) do |x, _|
        x = settle(x)
        emit "if !#{first} { cx.rt.add(#{text("/")}) }"
        emit "#{first} = false"
        emit(x.type == :int ? "cx.rt.add_int(#{x.code})" : "cx.rt.add(#{x.code})")
      end
      hold("cx.rt.done(#{at})", :str)
    end
    def cache_keyed(node, n)
      return super unless @cache_at
      at, @cache_at = @cache_at, nil
      v = expr(node)
      # One of several kinds, a list among them: as in the cache itself (cache.rb).
      if !v.parts && any?(t = real_type(v)) && kinds_of(t).any? { tup?(_1) || arr?(_1) }
        v = held(settle(v))
        flag = tmp
        emit "let #{flag} = false"
        @mem_key = true
        name = held(settle(fan(v) { |x| emit "#{flag} = true" if tup?(x.type) || arr?(x.type); settle(V.new(nil, :str, nil, [settle(cache_name(x, n))])) }))
        @mem_key = false
        @cache_at = at
        return [hold("cx.rt.cache_named(#{at}, #{name.code})?", :str), name, flag]
      end
      listed = (v.parts && v.parts[0] == :list) || tup?(real_type(v)) || arr?(real_type(v))
      @mem_key = true
      name = held(settle(cache_name(v, n)))
      @mem_key = false
      @cache_at = at
      [hold("cx.rt.cache_named(#{at}, #{name.code})?", :str), name, listed]
    end

    # ---------- locks ----------

    # A Mutex or a Monitor guards what the process keeps against two requests at once. Here one request runs at a
    # time (the program's own lock is around every answer), so `synchronize` is its block. Whether a lock is taken
    # just now (try_lock, locked?) is Rails' to say.
    def lock?(x) = x.instance_of?(Thread::Mutex) || (defined?(Monitor) && x.instance_of?(Monitor))
    # A list of locks: which is taken, by a number worked out without side effects, does not matter where one request
    # runs at a time; its size is what it was.
    LOCK_PICKS = %i[[] at fetch sample first last].freeze
    PURE_PICK = %i[hash % length size + - * abs to_i].freeze
    def pure_pick?(x)
      case x
      when Prism::LocalVariableReadNode, Prism::InstanceVariableReadNode, Prism::IntegerNode, Prism::StringNode, Prism::SymbolNode, Prism::NilNode, Prism::SelfNode then true
      when Prism::ArrayNode then x.elements.all? { pure_pick?(_1) }
      when Prism::ParenthesesNode then x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1 && pure_pick?(x.body.body[0])
      when Prism::CallNode then PURE_PICK.include?(x.name) && !x.block && (x.receiver.nil? ? false : pure_pick?(x.receiver)) && (x.arguments&.arguments || []).all? { pure_pick?(_1) }
      else false
      end
    end
    def lock_list_call(me, n, args)
      return from_ruby(me.lit) if %i[length size count].include?(n.name) && args.empty? && !n.block
      return V.new("0", :held_lock) if LOCK_PICKS.include?(n.name) && !n.block && args.all? { pure_pick?(_1) }
      nope("`#{n.name}` on a list of locks", n)
    end
    def lock_call(me, n, args)
      nope("`#{n.name}` on a lock", n) unless n.name == :synchronize && args.empty? && n.block
      call_block(blk_of(n.block), [])
    end

    # ---------- what is only for later ----------

    # A method of the app whose whole effect is to note something for a thread of its own that refreshes values before
    # they lapse (an entry in a Concurrent::Map, a timer started once): nothing a page says depends on it, since a
    # value that is not refreshed is worked out at the next read and is never older than its own time. Each was read;
    # it is known here by the start of the SHA-256 of its source, so another one, or this one changed, is not skipped.
    #   2eaddd633fa80bef  the club's Recall.remember (app/models/recall.rb): notes the block under its key in a
    #     Concurrent::Map and starts a Concurrent::TimerTask once; the map is read by that task only.
    #   2a00e1e89ded6bc6  an app's memo module, `remember`: the same two things (an entry in a Concurrent::Map that
    #     only its refresher reads, and the refresher started once, not in tests).
    LATER = %w[2eaddd633fa80bef 2a00e1e89ded6bc6].freeze
    def later?(d) = d && d != :none && d.respond_to?(:node) && d.node.is_a?(Prism::DefNode) && LATER.include?(Digest::SHA256.hexdigest(d.node.slice.gsub(/\s+/, " "))[0, 16])
    def call_def(d, me, args, node, **o)
      if later?(d)
        args.each { |a| settle(a) unless static?(a) }
        return NIL
      end
      super
    end
  end
  class Facts
    module Asks
      # What a module's attribute or a constant holds: its class and, for a store, its options; a plain value as it is.
      def self.held(_app, where)
        x = if where.start_with?("constant ") then Object.const_get(where.delete_prefix("constant "))
            elsif where.include?("@") then m, _, name = where.rpartition("@"); Object.const_get(m).instance_variable_get(:"@#{name}")
            else m, _, name = where.rpartition("."); Object.const_get(m).class_variable_get(:"@@#{name}") end
        next_is_map = defined?(Concurrent::Map) && x.instance_of?(Concurrent::Map)
        return "Concurrent::Map" if next_is_map
        x.is_a?(ActiveSupport::Cache::Store) ? [x.class.name, x.options.to_h.transform_values { _1.is_a?(Numeric) || _1.is_a?(String) || _1 == true || _1 == false || _1.nil? ? _1 : _1.class.name }.sort_by { _1.to_s }.map { |k, v| [k.to_s, v] }] : x.inspect
      rescue NameError
        nil
      end
      # True while the place holds nothing yet, or what it held at the build.
      def self.held_if_there(app, where, was)
        now = held(app, where)
        now.nil? || now == "nil" || now.inspect == was
      end
    end
  end
  class Compiler
    prepend Stores
  end
end
