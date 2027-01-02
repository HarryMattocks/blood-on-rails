module Bor
  class Fn
    # The template being written, as Rails' @current_template has it: the innermost one that is rendering. A helper
    # compiled as a function of its own has none; one that asks for it is written in place, in its template.
    attr_accessor :template_now
  end

  # Fragments of a page kept in Rails.cache as Rails keeps them (Action View's CacheHelper, Action Pack's
  # Caching::Fragments, the collection renderer's `cached:`): under the key Rails makes, with the version it gives, the
  # text as Rails writes it. What one side keeps, the other finds.
  #
  # The key is [:views, ENV["RAILS_CACHE_ID"] || ENV["RAILS_APP_VERSION"], *fragment_cache_keys, *name], laid out by
  # ActiveSupport::Cache: a record is its cache_key, a list its things with / between. The name a page gives is
  # ["virtual/path:digest", key], the digest being ActionView::Digestor's for the template in hand, asked at the build.
  # The version is the versions of the records in the key; with none it is a text of nothing but strokes, in US-ASCII.
  module Fragments
    NIL = V.new(".None", :nil).freeze
    def static?(v) = v.type == :frag_name || super
    def blood(t) = t == :frag_key ? "(rt.S, rt.S)" : t == :frag_said ? "rt.S" : super
    def zero(t) = t == :frag_key ? "(rt.S { v: 0 }, rt.S { v: 0 })" : t == :frag_said ? zero(:str) : super
    def show(t) = t == :frag_said || t == :frag_key ? "the key of a fragment" : t == :frag_name ? "the name of a fragment" : super

    # ---------- the template in hand ----------

    def function(key, name, args: {}, **opts, &block)
      return super unless key.is_a?(Array) && key[0] == :view && opts[:kind] == :view && key[1].is_a?(String) && key[2].is_a?(String)
      at = [for_all_tongues(key[1]), key[2]]
      super(key, name, args:, **opts) { @fn.template_now = at; block.call }
    end
    def partial_here(name, locals, blk)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      was = @fn.template_now
      @fn.template_now = [for_all_tongues("#{dir}/_#{base}"), @fn.format || "html"]
      super
    ensure
      @fn.template_now = was
    end
    # The template a fragment's name is made in. A helper compiled once for many pages cannot say: it is written in
    # place, in the template that calls it.
    def template_in_hand(n)
      return @fn.template_now if @fn.template_now
      raise StaticReturn.new(@fn.key) if @fn.def_node && !@fn.ret && @fn.prefix == "" && @fn.kind == :view
      nope("the name of a fragment outside a template", n)
    end

    # "virtual/path:digest" of a template, as Rails' digest_path_from_template makes it.
    def digest_path(at, n)
      path, format = at
      k = Object.const_get(@fn.raw_cls)
      note(:cattr, :_view_cache_dependencies)
      nope("a fragment in a page whose controller has a view_cache_dependency", n) if k._view_cache_dependencies.any?
      nope("a fragment in a page whose controller looks for templates elsewhere", n) unless k.view_paths.map(&:to_s) == ActionController::Base.view_paths.map(&:to_s)
      by = (@digest_paths ||= {})[at] ||= begin
        # A render whose name is worked out has no template to digest: Rails logs so, and so does nothing here.
        work = lambda do |lang, variants|
          finder = ActionView::LookupContext.new(k.view_paths, formats: [format.to_sym], locale: [lang, *(I18n.fallbacks[lang] if I18n.respond_to?(:fallbacks)), I18n.default_locale].uniq, variants:)
          ActionView::Digestor.digest(name: path, format: format.to_sym, finder:, dependencies: [])
        end
        # With templates that are one language's or one variant's, it is asked for each of them.
        ways = views_by_language? ? [[], *view_variants.map { [_1] }] : [[]]
        found = -> { (views_by_language? ? langs : langs.first(1)).to_h { |l| [l, ways.map { |v| work.(l, v) }.uniq] } }
        log, ActionView::Base.logger = ActionView::Base.logger, nil
        digests = begin found.() ensure ActionView::Base.logger = log end
        nope("a fragment whose digest is another in a variant", n) if digests.values.any? { _1.size > 1 }
        digests.transform_values { |(d)| d.present? ? "#{path}:#{d}" : path }
      end
      by.values.uniq.size == 1 ? from_ruby(by.values[0]) : held(settle(by_lang { from_ruby(by[t_lang]) }))
    end
    # The variants the app has a template for (show.html+phone.erb).
    def view_variants = @view_variants ||= Rails.application.config.paths["app/views"].existent.flat_map { |d| Dir.glob("#{d}/**/*+*").select { File.file?(_1) }.map { |f| File.basename(f)[/\+([\w-]+)/, 1] } }.compact.uniq.map(&:to_sym)
    # Whether a template is one language's or one variant's: its digest is then asked for each of them.
    def views_by_language?
      @views_by_language = Rails.application.config.paths["app/views"].existent.any? { |d| Dir.glob("#{d}/**/*").any? { |f| File.file?(f) && (File.basename(f).count(".") > 2 || File.basename(f).include?("+")) } } if @views_by_language.nil?
      @views_by_language
    end

    # ---------- names and keys ----------

    # cache_fragment_name(name, skip_digest:, digest_path:): the name with the template's digest in front.
    def fragment_name(name, n, skip: nil, digest: nil)
      return name if skip && truth(settle(skip)) == "true"
      nope("skip_digest: that is worked out", n) if skip && truth(settle(skip)) != "false"
      nope("a fragment named by a hash (an address)", n) if name.type == :options || hash?(name.type)
      path = digest || digest_path(template_in_hand(n), n)
      V.new(nil, :frag_name, [path, name])
    end
    def do_cache_fragment_name(n, args)
      return super unless view? || @fn.kind == :view
      vals, named = arguments(args)
      nope("cache_fragment_name with #{vals.size} names", n) if vals.size > 1 || (named.keys - %i[skip_digest digest_path]).any?
      d = named[:digest_path]
      d = settle(d) if d
      nope("digest_path: #{show(d.type)}", n) if d && d.type != :str
      fragment_name(vals[0] || V.new(nil, :options, {}), n, skip: named[:skip_digest], digest: d)
    end

    # What a name stands for in a key, and in the version: [text or V, version parts or nil, a record in it].
    # A version is joined by Array#join, whose text has the encoding of its first part: a record's version is UTF-8, and
    # that of nil, a time or a list with none in it US-ASCII, which Marshal writes otherwise.
    def records_in(got) = got.find { _1[1] }&.[](2) || false
    def frag_part(v, n)
      # nil within a list: nothing between its strokes, and an empty version (nil.to_a is []).
      return ["", [""], false] if v.type == :nil
      v = real(v) unless v.parts && v.parts[0] == :list
      if (v.parts && v.parts[0] == :list) || tup?(v.type)
        items = v.parts && v.parts[0] == :list ? v.parts[1] : spread(held(settle(v)), 0)
        # One that may be nil, a list or a record, by turns: the whole list is put together while the program runs.
        if items.any? { frag_unsure?(_1) }
          return frag_run(n) do |one|
            items.each_with_index { |x, i| frag_unsure?(x) ? fan(x) { |y| one.(i.zero?.to_s, y) } : one.(i.zero?.to_s, x) }
          end
        end
        got = items.map { frag_part(_1, n) }
        name = items.size == 1 ? got[0][0] : V.new(nil, :str, nil, squeeze(got.flat_map.with_index { |g, i| [*("/" if i.positive?), g[0]] }))
        vers = got.map { _1[1] }.compact
        return [name, vers.flat_map.with_index { |x, i| [*("/" if i.positive?), *x] }, records_in(got)]
      end
      v = settle(v)
      # A list worked out while the program runs: its things with strokes between.
      if arr?(v.type)
        return frag_list(held(v), n)
      end
      return frag_hash(v, n) if hash?(v.type)
      # A thing of the app's own that says its key: that, and its version where it has one.
      if v.type.is_a?(Array) && v.type[0] == :inst
        k = klass(v.type)
        nope("#{show(v.type)} in the name of a fragment", n) unless @app.find_def(k, :cache_key) && !k.method_defined?(:to_a)
        v = held(v)
        key = settle(to_text(inst_call(v, Hashes::Rewritten.new(n, [], nil, :cache_key), [], true)))
        return [held(key), nil, false] unless k.method_defined?(:cache_version)
        nope("#{show(v.type)}, which has a version, in the name of a fragment", n)
      end
      if v.type.is_a?(Array) && v.type[0] == :obj
        key = obj_call(v, Hashes::Rewritten.new(n, [], nil, :cache_key), [], true)
        ver = obj_call(v, Hashes::Rewritten.new(n, [], nil, :cache_version), [], true)
        return [held(settle(key)), [held(settle(ver))], true]
      end
      nope("#{show(v.type)} in the name of a fragment", n) if (opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :obj) || arr?(v.type) || hash?(v.type) || v.type == :options
      # What answers to_a has the version of its to_a: a time's ten plain fields give an empty one, as nil does.
      [cache_part(v, n, true), ([""] if TIMES.include?(v.type)), false]
    end
    TIMES = %i[time moment ztime].freeze
    # The name of a list, its version, and whether a record's stands first in it, all worked out while the program runs. Rails writes
    # one part of a version for whatever has one or is a list (nil is an empty one), with strokes between. The block is
    # given what adds a thing: its place in the list, as code, and the thing.
    def frag_run(n)
      name, vers, some, rec = tmp, tmp, tmp, tmp
      emit "let #{name}: rt.S = #{zero(:str)}"
      emit "let #{vers}: rt.S = #{zero(:str)}"
      emit "let #{some} = false"
      emit "let #{rec} = false"
      part = lambda do |more|
        emit "#{vers} = cx.rt.of([#{vers}, if #{some} { #{text("/")} } else { #{text("")} }, #{more}])"
        emit "#{some} = true"
      end
      one = lambda do |first, x|
        got = frag_part(x, n)
        said = got[0].is_a?(String) ? text(got[0]) : settle(V.new(nil, :str, nil, [got[0]])).code
        if got[1]
          emit "if !#{some} { #{rec} = #{got[2]} }" if got[2]
          part.(settle(V.new(nil, :str, nil, squeeze(got[1]))).then { |v| v.lit.is_a?(String) ? text(v.lit) : v.code })
        end
        emit "#{name} = cx.rt.of([#{name}, if #{first} { #{text("")} } else { #{text("/")} }, #{said}])"
        NIL
      end
      yield one
      [V.new(name, :str), [V.new(vers, :str)], rec]
    end
    # Whether what a thing adds to the version is known only when the program runs: nil or a list among its kinds.
    def frag_unsure?(x)
      return false if !x.is_a?(V) || (x.parts && x.parts[0] == :list) || static?(x)
      t = real_type(x)
      (any?(t) || opt?(t)) && kinds_of(t).any? { |k| k == :nil || k.is_a?(Array) }
    end
    def frag_list(v, n)
      i = tmp
      frag_run(n) do |one|
        code, = lines do
          @fn.depth += 1
          fan(V.new("#{slot(arrays(v.type[1]), v)}[#{i}]", v.type[1])) { |x| one.("#{i} == 0", x) }
          @fn.depth -= 1
        end
        emit "for #{i} in 0..#{slot(arrays(v.type[1]), v)}.len() {"
        @fn.lines.concat(code)
        emit "}"
      end
    end
    # A hash in a key: "name=value" for each, in the order of those texts; each pair is a list to the version.
    def frag_hash(v, n)
      v = held(v)
      said = new_list(:str)
      vers, first = tmp, tmp
      emit "let #{vers}: rt.S = #{zero(:str)}"
      emit "let #{first} = true"
      walk(v) do |k, x|
        nope("a hash of #{show(v.type[1])} in the name of a fragment", n) unless %i[str sym].include?(k.type)
        pair = fan(x) do |y|
          nope("a hash with #{show(y.type)} in the name of a fragment", n) unless %i[nil str safe sym int bool].include?(y.type)
          settle(V.new(nil, :str, nil, y.type == :nil ? [k, "="] : [k, "=", y]))
        end
        emit "#{slot(arrays(:str), said)}.push(#{pair.code})" unless pair.type == :never
        emit "if !#{first} { #{vers} = cx.rt.of([#{vers}, #{text("/")}]) }"
        emit "#{first} = false"
      end
      sorted = held(settle(typed_call(said, Hashes::Rewritten.new(n, [], nil, :sort), [], true)))
      [frag_list(sorted, n)[0], [V.new(vers, :str)], false]
    end
    # A list whose things are known (a tuple, as a list given on is held) as a list of them, all the way down.
    # Array(name) in the app's own combined_fragment_cache_key: the list Rails hands it ([digest path, name]), as parts
    # the compiler knows.
    def array_of(v, n) = v.is_a?(V) && v.type == :frag_name ? list_of(v.lit.map { frag_listed(_1) }) : super
    # A name of a fragment inside a list (the app's own combined_fragment_cache_key hands [..., key] to Rails') is a
    # list within the list, as Rails' flatten!(1) leaves it: its key and its version are made of its parts.
    def frag_listed(x, inner = false)
      return x unless x.is_a?(V)
      return list_of(x.lit.map { frag_listed(_1, true) }) if x.type == :frag_name && inner
      return V.new(nil, :frag_name, x.lit.map { frag_listed(_1, true) }) if x.type == :frag_name
      return V.new(x.code, x.type, x.lit, [:list, x.parts[1].map { frag_listed(_1, true) }], x.root) if x.parts && x.parts[0] == :list
      return V.new(nil, x.type, nil, [:list, spread(held(settle(x)), 0).map { frag_listed(_1, true) }]) if !x.parts && tup?(real_type(x))
      x
    end
    # A name that may be nil itself: Rails leaves it out of the key (compact!).
    def optional_top(x)
      return nil unless x.is_a?(V) && !(x.parts && x.parts[0] == :list)
      return x.lit.lazy.filter_map { optional_top(_1) }.first if x.type == :frag_name
      x if opt?(real_type(x)) && !static?(x)
    end
    def unsure_top(x)
      return nil unless x.is_a?(V) && !(x.parts && x.parts[0] == :list)
      return x.lit.lazy.filter_map { unsure_top(_1) }.first if x.type == :frag_name
      x if any?(real_type(x)) && frag_unsure?(x)
    end
    def frag_replaced(x, from, to)
      return to if x.equal?(from)
      return V.new(nil, :frag_name, x.lit.map { frag_replaced(_1, from, to) }) if x.is_a?(V) && x.type == :frag_name
      return V.new(x.code, x.type, x.lit, [:list, x.parts[1].map { frag_replaced(_1, from, to) }], x.root) if x.is_a?(V) && x.parts && x.parts[0] == :list
      x
    end
    # The fragment's key, as combined_fragment_cache_key makes it: a list, so its version is that of its things.
    def fragment_key(name, n, depth = 0)
      name = frag_listed(name) if depth.zero?
      if (o = optional_top(name))
        h = held(settle(o))
        name = frag_replaced(name, o, h)
        out, r = tmp, tmp
        emit "let #{out}: (rt.S, rt.S) = (rt.S { v: 0 }, rt.S { v: 0 })"
        yes, a = lines { fragment_key(frag_replaced(name, h, V.new(r, h.type[1])), n, depth + 1) }
        no, b = lines { fragment_key(frag_replaced(name, h, NIL), n, depth + 1) }
        emit "if #{h.code} is .Some(#{r}) {"
        @fn.lines.concat(yes)
        emit "#{out} = #{a.code}"
        emit "} else {"
        @fn.lines.concat(no)
        emit "#{out} = #{b.code}"
        emit "}"
        return V.new(out, :frag_key)
      end
      # One of several kinds at the top, nil or a list or a record among them: the key is made for the kind it is.
      if (o = unsure_top(name))
        h = held(settle(o))
        name = frag_replaced(name, o, h)
        return held(fan(h) { |x| fragment_key(frag_replaced(name, h, x), n, depth + 1) })
      end
      k = Object.const_get(@fn.raw_cls)
      # The app's own, whose super is Rails' with the name it is given: for every name, nil or of any kind, as Rails calls it.
      if !@in_own_key && hook(k, :combined_fragment_cache_key)
        v = with_ctx(ctx_now.merge(kind: :controller, me: nil)) do
          through_own(:combined_fragment_cache_key, [name], n) do |given|
            nope("super of combined_fragment_cache_key with #{given.size} arguments", n) unless given.size == 1
            @in_own_key, was = true, @in_own_key
            begin
              fragment_key(given[0], n)
            ensure
              @in_own_key = was
            end
          end
        end
        v = settle(v)
        nope("combined_fragment_cache_key of the app's own that gives #{show(v.type)}", n) unless v.type == :frag_key
        return v
      end
      # A list that may be nil among the things at the top (the app's own hands Rails [version, ...] where the version
      # may be nil): there it is a list within the list, with a version of its own; nil, it is not there at all (compact!).
      listed = name.type == :frag_name ? name.lit : (name.parts && name.parts[0] == :list) ? name.parts[1] : []
      if (o = listed.find { _1.is_a?(V) && !(_1.parts && _1.parts[0] == :list) && opt?(real_type(_1)) && !static?(_1) && real_type(_1)[1].is_a?(Array) })
        h = held(settle(o))
        out, r = tmp, tmp
        emit "let #{out}: (rt.S, rt.S) = (rt.S { v: 0 }, rt.S { v: 0 })"
        yes, a = lines { fragment_key(frag_replaced(name, o, V.new(r, h.type[1])), n, depth + 1) }
        no, b = lines { fragment_key(frag_replaced(name, o, NIL), n, depth + 1) }
        emit "if #{h.code} is .Some(#{r}) {"
        @fn.lines.concat(yes)
        emit "#{out} = #{a.code}"
        emit "} else {"
        @fn.lines.concat(no)
        emit "#{out} = #{b.code}"
        emit "}"
        return V.new(out, :frag_key)
      end
      note(:cattr, :fragment_cache_keys)
      heads = k.fragment_cache_keys.map do |l|
        file = l.source_location&.first.to_s
        next from_ruby(l.binding.local_variable_get(:value)) if file.end_with?("abstract_controller/caching/fragments.rb") && l.binding.local_variable_defined?(:value)
        # A block of the app's: run on the controller, as instance_exec runs it.
        node, at = @app.lambda_node(l)
        nope("fragment_cache_key with a block that takes something", n) if node.parameters
        v = with_ctx({ file: at, mod: @app.module_at(l.source_location) || k, kind: :controller, me: nil }) { scope(closed_over(l, node)) { settle(body(node.body)) } }
        v.type == :nil || static?(v) || (v.parts && v.parts[0] == :list) ? v : held(v)
      end
      tail = name.type == :frag_name ? name.lit : (name.parts && name.parts[0] == :list) ? name.parts[1] : [name]
      # A list worked out while the program runs, as the whole name (skip_digest:): its things stand at the top, so they
      # add nothing to the version. With nothing in it, Rails' key has one part less: Rails' to make.
      spread_out = nil
      if name.type != :frag_name && !name.parts && arr?(real_type(name))
        nope("a list of #{show(real_type(name)[1])} worked out while the program runs, as the name of a fragment", n) unless %i[str sym int].include?(real_type(name)[1])
        spread_out = held(settle(name))
        emit "if #{slot(arrays(spread_out.type[1]), spread_out)}.len() == 0 { fail cx.rt.elsewhere(\"a fragment named by an empty list\") }"
        tail = [spread_out]
      end
      # flatten!(1) and compact!: what stands at the top that is nil is left out.
      top = [*heads.flat_map { |h| h.parts && h.parts[0] == :list ? h.parts[1] : [h] }, *tail].reject { _1.type == :nil }
      maybe_nil = ->(x) { !(x.parts && x.parts[0] == :list) && opt?(real_type(x)) }
      nope("a fragment's name that may be nil", n) if maybe_nil.(top.last)
      # What the controller puts in front (fragment_cache_key) may be nil too: it is there with its stroke, or not at all.
      got = top.map do |x|
        next [(g = frag_part(x, n))[0], x.equal?(spread_out) ? nil : g[1], x.equal?(spread_out) ? false : g[2]] unless maybe_nil.(x)
        x = held(settle(x))
        nope("a fragment's name with #{show(x.type)} in front", n) if x.type[1].is_a?(Array)
        out, r = tmp, tmp
        emit "let #{out}: rt.S = #{zero(:str)}"
        emit "if #{x.code} is .Some(#{r}) {"
        part = settle(V.new(nil, :str, nil, [frag_part(V.new(r, x.type[1]), n)[0], "/"]))
        emit "#{out} = #{part.code}"
        emit "}"
        [V.new(out, :str), nil, false, :with_its_stroke]
      end
      words = got.flat_map.with_index { |g, i| [g[0], *("/" unless g[3] || i == got.size - 1)] }
      name_v = held(settle(V.new(nil, :str, nil, squeeze([views_prefix, *words]))))
      vers = got.map { _1[1] }.compact
      parts = vers.flat_map.with_index { |x, i| [*("/" if i.positive?), *x] }
      version = if (rec = records_in(got)) == true
                  held(settle(V.new(nil, :str, nil, squeeze(parts)))).code
                elsif rec
                  whole = held(settle(V.new(nil, :str, nil, squeeze(parts)))).code
                  hold("(if #{rec} { #{whole} } else { cx.rt.marshal_ascii(#{whole}) })", :str).code
                else
                  # With no record it is nothing but strokes, in US-ASCII: written as Marshal writes such a text.
                  parts.any?(V) ? hold("cx.rt.marshal_ascii(#{settle(V.new(nil, :str, nil, squeeze(parts))).code})", :str).code : text(Marshal.dump(parts.join.dup.force_encoding(Encoding::US_ASCII)))
                end
      hold("(#{name_v.code}, #{version})", :frag_key)
    end
    # "views/", with RAILS_CACHE_ID or RAILS_APP_VERSION and a stroke after it where the server has one.
    def views_prefix
      a, b = env("RAILS_CACHE_ID", nil), env("RAILS_APP_VERSION", nil)
      id, t, at = tmp, tmp, tmp
      emit "let #{id}: Option<rt.S> = match #{a.code} { .Some(x) => .Some(x), .None => #{b.code} }"
      emit "let #{t} = { let #{at} = cx.rt.begin()\ncx.rt.add(#{text("views/")})\nif #{id} is .Some(x) { cx.rt.add(x)\ncx.rt.add(#{text("/")}) }\ncx.rt.done(#{at}) }"
      V.new(t, :str)
    end

    # ---------- reading and writing ----------

    # Where the controller keeps fragments in a store of its own, what Rails.cache is kept by does not matter to them.
    def fragments_kept?(n)
      at = frag_store_at(n)
      cache_kept?(n) unless at
      k = Object.const_get(@fn.raw_cls)
      nope("fragments kept elsewhere than in Rails.cache", n) unless at || keeps_in_rails_cache?(k)
    end
    # Where the controller keeps its fragments when it says so itself (its own cache_store): a store in memory of the
    # app's own (stores.rb), which its keys are kept in; nil for Rails.cache.
    def frag_store_at(n)
      k = Object.const_get(@fn.raw_cls)
      note(:own, :cache_store, :controller)
      d = hook(k, :cache_store) or return nil
      v = with_ctx(ctx_now.merge(kind: :controller, me: nil)) { settle(call_def(d, nil, [], d.node, kind: :controller, mod: d.owner)) }
      nope("fragments kept in #{show(v.type)}", n) unless mem?(v.type) && v.type[2].nil?
      v.type[1]
    end
    def in_frag_store(n)
      at = frag_store_at(n) or return yield
      was, @cache_at = @cache_at, at
      begin
        yield
      ensure
        @cache_at = was
      end
    end
    # Whether the controller keeps fragments at all (perform_caching), as a condition.
    def caching_on = truth(caching_value)
    # perform_caching as the controller answers it: the app's own, whose super is Rails' setting, or the setting.
    def caching_value
      k = Object.const_get(@fn.raw_cls)
      note(:cattr, :perform_caching)
      base = k.perform_caching == ActionController::Base.perform_caching ? ActionController::Base : Object.const_get(@fn.cls)
      rails = -> { settle(settled(k.perform_caching, ["call", base.name, "perform_caching", []], [], "perform_caching")) }
      note(:own, :perform_caching, :controller)
      d = hook(k, :perform_caching) or return rails.()
      held(settle(with_ctx(ctx_now.merge(kind: :controller, me: nil)) { through_own(:perform_caching, [], d.node) { |_| rails.() } }))
    end
    # What Rails.cache would act on and this code does not. Any other option (`l1: 30.seconds`) is for the app's own
    # read_fragment and write_fragment: a store of Rails passes over an option it does not know.
    FRAG_OTHER = %i[namespace raw force coder serializer compressor unless_exist version expires_at expired_at expire_in expired_in skip_nil].freeze
    def frag_options(o, n)
      extra = o.keys & FRAG_OTHER
      nope("a fragment kept with #{extra.join(", ")}", n) if extra.any?
      o
    end
    # The key in the store: Rails.cache's, or the name in one of the app's own stores in memory.
    def frag_store_key(fk) = @cache_at ? "cx.rt.cache_named(#{@cache_at}, #{fk.code}.0)?" : "cx.rt.cache_key(#{fk.code}.0)?"
    # What is kept under the key, as read_fragment gives it: a text (html_safe), or -1 for none; nil and false are none.
    def fragment_read(fk)
      cache_ready
      hit = hold("cx.rt.cache_read(#{frag_store_key(fk)}, #{fk.code}.1, true, 0, 0)?", :int)
      kind = hold("(if #{hit.code} >= 0 { cx.rt.mv_kind(#{hit.code}.to_u32()).to_i64() } else { 0 })", :int)
      emit "if #{kind.code} != 0 && #{kind.code} != 2 && #{kind.code} != 5 && #{kind.code} != 14 { fail cx.rt.mv_other() }"
      [hit, V.new("(#{kind.code} == 5 || #{kind.code} == 14)", :bool)]
    end
    # write_fragment: the text as a String (to_str of what was captured), with the options of the page.
    def fragment_write(fk, content, o, n)
      cache_ready
      compress, threshold = cache_packing(o, n)
      emit "let _ = cx.rt.cache_write(#{frag_store_key(fk)}, cx.rt.mv_str(#{content.code}), #{cache_seconds(o[:expires_in], n)}, #{fk.code}.1, true, #{compress}, #{threshold})?"
    end
    def read_fragment_here(name, o, n, own_store: true)
      fk = fragment_key(name, n)
      hit, found = own_store ? in_frag_store(n) { fragment_read(fk) } : fragment_read(fk)
      out = tmp
      emit "let #{out}: Option<rt.S> = .None"
      emit "if #{found.code} { #{out} = .Some(cx.rt.mv_s(#{hit.code}.to_u32())) }"
      V.new(out, [:opt, :safe])
    end

    # `cache name, options do ... end` in a page: what is kept is written; else the block, which is kept.
    def fragment(name_node, opts_node, blk, n)
      fragments_kept?(n)
      on = caching_on
      return (call_block(blk, []); NIL) if on == "false"
      name = name_node ? (name_node.is_a?(V) ? name_node : expr(name_node)) : V.new(nil, :options, {})
      o = opts_node ? (opts_node.is_a?(V) ? opts_node : expr(opts_node)) : V.new(nil, :options, {})
      nope("the options of a fragment that are worked out", n) unless o.type == :options
      o = frag_options(o.lit, n)
      kept, = lines do
        @fn.depth += 1
        fname = fragment_name(name, n, skip: o[:skip_digest])
        given = V.new(nil, :options, o)
        got = settle(through_own(:read_fragment, [fname, given], n) { |vals| rails_read_fragment(vals, n) })
        # The app's own may find a value of any kind: a text is what the page has, nil is none, and the rest is Rails'.
        if any?(got.type) || (opt?(got.type) && !%i[str safe].include?(got.type[1]))
          out = tmp
          emit "let #{out}: Option<rt.S> = .None"
          fan(got) do |x|
            next NIL if x.type == :nil
            nope("a fragment that is #{show(x.type)}", n) unless %i[str safe].include?(x.type)
            emit "#{out} = .Some(#{x.code})"
            NIL
          end
          got = V.new(out, [:opt, :safe])
        end
        nope("read_fragment that gives #{show(got.type)}", n) unless [[:opt, :safe], [:opt, :str], :nil, :safe, :str].include?(got.type)
        got = held(got)
        found = opt?(got.type) ? "#{got.code} is .Some(_)" : got.type == :nil ? "false" : "true"
        emit "if #{found} { cx.rt.raw(#{opt?(got.type) ? "#{got.code} ?? rt.S { v: 0 }" : got.type == :nil ? "rt.S { v: 0 }" : got.code}) } else {"
        made, c = lines { held(capture { call_block(blk, []) }) }
        @fn.lines.concat(made)
        # What write_fragment gives is what the page has.
        w = settle(through_own(:write_fragment, [fname, c, given], n) { |vals| rails_write_fragment(vals, n) })
        if opt?(w.type) && %i[str safe].include?(w.type[1])
          x = tmp
          emit "let .Some(#{x}) = #{held(w).code} else { fail cx.rt.elsewhere(\"a fragment that write_fragment gives as nil\") }"
          w = V.new(x, w.type[1])
        end
        nope("write_fragment that gives #{show(w.type)}", n) unless %i[str safe].include?(w.type)
        emit "cx.rt.raw(#{w.code})"
        emit "}"
        @fn.depth -= 1
      end
      return (@fn.lines.concat(kept); NIL) if on == "true"
      plain, = lines { @fn.depth += 1; call_block(blk, []); @fn.depth -= 1 }
      emit "if #{on} {"
      @fn.lines.concat(kept)
      emit "} else {"
      @fn.lines.concat(plain)
      emit "}"
      NIL
    end
    # controller.read_fragment(name, options) and write_fragment(name, content, options) as the page calls them: the
    # app's own version where it has one, written in place, whose `super` is Rails' own with what super is given.
    def through_own(name, vals, n, &rails)
      k = Object.const_get(@fn.raw_cls)
      note(:own, name, :controller)
      d = hook(k, name) or return rails.(vals)
      (@in_place ||= {}.compare_by_identity)[d.node] = true
      was = (@frag_supers ||= {}.compare_by_identity)[d.node]
      @frag_supers[d.node] = rails
      begin
        call_def(d, nil, vals, n, kind: :controller, mod: d.owner)
      ensure
        @frag_supers[d.node] = was
      end
    end
    def options_of_fragment(v, n)
      v = settle(v) unless v.type == :options
      return {} if v.type == :nil
      nope("the options of a fragment that are worked out", n) unless v.type == :options
      frag_options(v.lit, n)
    end
    # What Rails' own read_fragment gives: nil while caching is off.
    def rails_read_fragment(vals, n)
      nope("read_fragment with #{vals.size} arguments", n) unless vals.size.between?(1, 2)
      o = options_of_fragment(vals[1] || NIL, n)
      on = caching_on
      return NIL if on == "false"
      got = read_fragment_here(vals[0], o, n)
      return got if on == "true"
      out = tmp
      emit "let #{out}: Option<rt.S> = .None"
      emit "if #{on} { #{out} = #{got.code} }"
      V.new(out, got.type)
    end
    # Rails' own write_fragment: the content as a String, which it gives back.
    def rails_write_fragment(vals, n)
      nope("write_fragment with #{vals.size} arguments", n) unless vals.size.between?(2, 3)
      o = options_of_fragment(vals[2] || NIL, n)
      content = settle(vals[1])
      # nil has no to_str: Rails raises.
      if opt?(content.type) && %i[str safe].include?(content.type[1])
        x = tmp
        emit "let .Some(#{x}) = #{held(content).code} else { fail cx.rt.elsewhere(\"write_fragment of nil\") }"
        content = V.new(x, content.type[1])
      end
      nope("write_fragment of #{show(content.type)}", n) unless %i[str safe].include?(content.type)
      content = held(content)
      on = caching_on
      return content if on == "false"
      w, = lines { key = fragment_key(vals[0], n); in_frag_store(n) { fragment_write(key, content, o, n) } }
      emit "if #{on} {" unless on == "true"
      @fn.lines.concat(w)
      emit "}" unless on == "true"
      V.new(content.code, :str)
    end

    # In a controller's own method: its fragments by their names, and whether it keeps any.
    def own(n, args)
      if @fn.kind == :controller && n.receiver.nil? && !n.block && !own_def(@fn.raw_cls, n.name, :controller)
        return fragment_key(expr(args[0]), n) if n.name == :combined_fragment_cache_key && args.size == 1
        # cache_configured?: it keeps fragments, and has a store to keep them in.
        if n.name == :cache_configured? && args.empty?
          return V.new("false", :bool, false) unless Object.const_get(@fn.raw_cls).cache_store
          return V.new(caching_on, :bool)
        end
      end
      super
    end
    def free_call(n, args, used)
      if n.receiver.nil? && n.block.is_a?(Prism::BlockNode) && view? && %i[cache cache_if cache_unless].include?(n.name) && !@fn.vars.key?(n.name)
        note(:own, n.name, :view)
        # The app's own version, as Rails finds it before its own: its `super` is the fragment (`up`).
        return own(n, args) if own_def(@fn.raw_cls, n.name, :view)
        nope("cache_fragment_name of the app's own", n) if own_def(@fn.raw_cls, :cache_fragment_name, :view)
        list = args.reject { _1.is_a?(Prism::BlockArgumentNode) }
        if n.name == :cache
          nope("cache with #{list.size} arguments", n) if list.size > 2
          return fragment(list[0], list[1], blk_of(n.block), n)
        end
        nope("#{n.name} with #{list.size} arguments", n) unless list.size.between?(1, 3)
        c = truth(settle(expr(list[0])))
        c = "!(#{c})" if n.name == :cache_unless
        # The name and the options are worked out whatever the condition says, as Ruby hands them over.
        name = list[1] ? expr(list[1]) : nil
        name = held(settle(name)) if name && !static?(name) && !(name.parts && name.parts[0] == :list)
        o = list[2] ? expr(list[2]) : nil
        yes, = lines { fragment(name, o, blk_of(n.block), n) }
        no, = lines { call_block(blk_of(n.block), []) }
        emit "if #{c} {"
        @fn.lines.concat(yes)
        emit "} else {"
        @fn.lines.concat(no)
        emit "}"
        return NIL
      end
      super
    end

    # ---------- a collection, cached: ----------

    # render partial: "x", collection: list, cached: true (or { expires_in: }). Each thing is kept under
    # combined_fragment_cache_key(cache_fragment_name(thing, digest_path: the partial's)) in the collection cache, which
    # is Rails.cache; what is not there is rendered and written, as Rails writes it. (`render list, cached: true` hands
    # `cached` to the partial as a local: Rails keeps nothing there.)
    def write_tag_render(n, args, block)
      return super unless args.size == 1 && args[0].is_a?(Prism::KeywordHashNode) && !block && view?
      o = expr(args[0]).lit
      return super unless o.is_a?(Hash) && o.key?(:cached) && o.key?(:partial) && o.key?(:collection)
      on_list = o[:cached]
      return super if on_list.type == :nil || on_list.lit == false
      list, as = o[:collection], o[:as]&.lit
      name = o[:partial].lit or nope("a cached collection whose partial is worked out", n)
      extra = o.keys - %i[cached partial collection as]
      nope("a cached collection with #{extra.join(", ")}", n) if extra.any?
      # cached: ->(thing) { key } (and in Rails 8.2 cached: { key: ->(thing) { key } }): each is kept under what the block
      # gives for it. All of them are loaded beforehand first, then every key is worked out, before any is rendered.
      key_fn = nil
      if on_list.type == :proc
        key_fn, on_list = on_list, from_ruby(true)
      elsif on_list.type == :options && on_list.lit[:key]&.type == :proc && ActionView::CollectionCaching.private_method_defined?(:callable_cache_key)
        key_fn, on_list = on_list.lit[:key], V.new(nil, :options, on_list.lit.except(:key))
      end
      ttl = nil
      wanted = "true"
      if on_list.type == :options
        nope("cached: with #{(on_list.lit.keys - %i[expires_in]).join(", ")}", n) if (on_list.lit.keys - %i[expires_in]).any?
        ttl = on_list.lit[:expires_in]
      elsif on_list.lit != true
        # Whatever Ruby counts as true: true, a text, a number; nil and false are not.
        nope("cached: #{show(on_list.type)}", n) if static?(on_list)
        wanted = truth(settle(on_list))
      end
      coll_at = collection_store(n)
      note(:own, :cache_fragment_name, :view)
      nope("cache_fragment_name of the app's own", n) if own_def(@fn.raw_cls, :cache_fragment_name, :view)
      # Rails reads and writes a collection in the collection cache alone.
      fragments_kept?(n) unless coll_at
      @own_list_render = [key_fn ? :plain : :cached, n] if @own_list_render
      v = need(list, :each)
      if v.type[0] == :rel
        # Rails' renderer loads beforehand what the query names, for what it renders: with a block for the keys, all of
        # them; else only what was not kept, and those kept are then not loaded beforehand.
        rel = held(v)
        if !key_fn && said_of(v.type[1]).any?
          emit "if cx.rt.preloads_any(#{rel.code}) { fail cx.rt.elsewhere(#{q("a cached collection of a query that loads beforehand, whose records are asked whether they are loaded")}) }"
        end
        v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{rel.code})?", [:arr, [:obj, v.type[1]]])
        emit "let _ = #{model_fn(rel.type[1], :preloaded)}(mut cx, #{rel.code}, #{v.code})?" if key_fn
      end
      t = v.type[1]
      nope("a cached collection of #{show(t)}", n) unless t.is_a?(Array) && t[0] == :obj
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      local = (as || base).to_sym
      path = digest_path(["#{dir}/_#{base}", @fn.format || "html"], n)
      on = caching_on
      v = hold(v.code, v.type) unless v.code.match?(/\A\w+\z/)
      i, x = tmp, tmp
      each = lambda do |kept|
        keys = nil
        if kept && key_fn
          keys, j, y = tmp, tmp, tmp
          code, = lines do
            fk = fragment_key(V.new(nil, :frag_name, [path, call_block(key_fn.lit, [V.new(y, t)])]), n)
            emit "#{keys}.push(#{fk.code})"
          end
          emit "let #{keys}: Vec<(rt.S, rt.S)> = []"
          emit "for #{j} in 0..#{slot(arrays(t), v)}.len() {"
          emit "let #{y} = #{slot(arrays(t), v)}[#{j}]"
          @fn.lines.concat(code)
          emit "}"
          # Two under one key are one to Rails: the last of them is rendered, for both.
          emit "for #{j} in 0..#{keys}.len() { for k in (#{j} + 1)..#{keys}.len() { if cx.rt.same(#{keys}[#{j}].0, #{keys}[k].0) { fail cx.rt.elsewhere(#{q("two things of a cached collection under one key")}) } } }"
        end
        code, = lines do
          r = V.new(x, t)
          unless kept
            partial("#{dir}/#{base}", { local => r })
            next
          end
          fk = keys ? V.new("#{keys}[#{i}]", :frag_key) : fragment_key(V.new(nil, :frag_name, [path, r]), n)
          # Rails' collection cache, whatever the controller's own cache_store says.
          got = if keys
            hit, found = in_collection_store(coll_at) { fragment_read(fk) }
            g = tmp
            emit "let #{g}: Option<rt.S> = .None"
            emit "if #{found.code} { #{g} = .Some(cx.rt.mv_s(#{hit.code}.to_u32())) }"
            V.new(g, [:opt, :safe])
          else
            in_collection_store(coll_at) { read_fragment_here(V.new(nil, :frag_name, [path, r]), {}, n, own_store: false) }
          end
          emit "if #{got.code} is .Some(_) { cx.rt.raw(#{got.code} ?? rt.S { v: 0 }) } else {"
          made, c = lines { held(capture { partial("#{dir}/#{base}", { local => r }) }) }
          @fn.lines.concat(made)
          in_collection_store(coll_at) { fragment_write(fk, c, { expires_in: ttl }.compact, n) }
          emit "cx.rt.raw(#{c.code})"
          emit "}"
        end
        emit "for #{i} in 0..#{slot(arrays(t), v)}.len() {"
        emit "let #{x} = #{slot(arrays(t), v)}[#{i}]"
        @fn.lines.concat(code)
        emit "}"
      end
      c = wanted == "true" ? on : on == "true" ? wanted : on == "false" ? "false" : "(#{on}) && (#{wanted})"
      return each.(true) if c == "true"
      return each.(false) if c == "false"
      emit "if #{c} {"
      each.(true)
      emit "} else {"
      each.(false)
      emit "}"
      NIL
    end

    # Where Rails' collection cache is: Rails.cache (nil), or a store in memory of the app's own that a constant holds
    # (ActionView::PartialRenderer.collection_cache = FragmentCache.store), which must be that very store at each start.
    def collection_store(n)
      cc = ActionView::PartialRenderer.collection_cache
      return nil if cc.equal?(Rails.cache)
      path = cc.instance_of?(ActiveSupport::Cache::MemoryStore) && constant_holding(cc)
      nope("a collection cache other than Rails.cache", n) unless path
      v = mem_store(cc, "constant #{path}", n) or nope("a collection cache other than Rails.cache", n)
      facts.same(["collection_cache_is", path], "the collection cache, which is #{path}")
      v.type[1]
    end
    def in_collection_store(at)
      was, @cache_at = @cache_at, at
      yield
    ensure
      @cache_at = was
    end
    # The one constant of the app's own, written in its source, that holds x.
    def constant_holding(x)
      (@constant_holding ||= {}.compare_by_identity).fetch(x) do
        found = []
        walk = lambda do |node, nest|
          nest += [node.constant_path.slice] if node.is_a?(Prism::ModuleNode) || node.is_a?(Prism::ClassNode)
          if node.is_a?(Prism::ConstantWriteNode)
            full = [*nest, node.name].join("::")
            found << full if (Object.const_get(full) rescue nil).equal?(x)
          end
          node.compact_child_nodes.each { walk[_1, nest] }
        end
        Dir[File.join(@app.dir, "{app,lib,config}/**/*.rb")].each { |f| walk[Prism.parse_file(f).value, []] if File.read(f).include?("MemoryStore") }
        @constant_holding[x] = found.uniq.size == 1 ? found[0] : nil
      end
    end

    # ---------- by hand ----------

    def own_controller_call(me, n, args, used)
      name = n.name
      if view? || @fn.kind == :controller
        return fragment_key(expr(args[0]), n) if name == :combined_fragment_cache_key && args.size == 1
        if %i[read_fragment write_fragment].include?(name)
          fragments_kept?(n)
          vals, named = arguments(args)
          vals << V.new(nil, :options, named) if named.any?
          return through_own(name, vals, n) { |given| name == :read_fragment ? rails_read_fragment(given, n) : rails_write_fragment(given, n) }
        end
      end
      super
    end
    # `super` in the app's own read_fragment or write_fragment: Rails' own, with what super hands on. In the app's own
    # `cache` helper: Rails' cache, with the page's block.
    def up(n, args, block, keys = nil)
      rails = @frag_supers&.[](@fn.def_node)
      cache = @fn.kind == :view && @fn.def_node.respond_to?(:name) && @fn.def_node.name == :cache && @fn.blk && !n.block.is_a?(Prism::BlockNode)
      return super unless rails || cache
      nope("super with a block in #{@fn.def_node.name}", n) if rails && block
      vals, named = arguments(args)
      named = keys.merge(named) if keys
      if cache
        nope("super of cache with #{vals.size} arguments", n) if vals.size > 2 || (vals.size == 2 && named.any?)
        return fragment(vals[0], vals[1] || (named.any? ? V.new(nil, :options, named) : nil), @fn.blk, n)
      end
      vals << V.new(nil, :options, named) if named.any?
      rails.(vals)
    end

    # A fragment's key where Rails.cache is asked: read_multi(*keys), and what it found asked by one of them.
    def cache_keyed(node, n)
      v = node.is_a?(V) ? node : expr(node)
      if v.type == :frag_said
        v = held(v)
        return [hold(@cache_at ? "cx.rt.cache_named(#{@cache_at}, #{v.code})?" : "cx.rt.cache_key(#{v.code})?", :str), V.new(v.code, :str), false]
      end
      return super unless v.type == :frag_key
      v = held(v)
      # One of the app's own stores in memory (stores.rb): the same name there, and never in Rails.cache.
      return [hold("cx.rt.cache_named(#{@cache_at}, #{v.code}.0)?", :str), V.new("#{v.code}.0", :str), FragVersion.new("#{v.code}.1")] if @cache_at
      [hold("cx.rt.cache_key(#{v.code}.0)?", :str), V.new("#{v.code}.0", :str), FragVersion.new("#{v.code}.1")]
    end
    FragVersion = Struct.new(:code)
    # The keys of what read_multi found (:frag_said): each is told from another by its name, and is a key again where
    # the cache is asked by it. Nothing else can be made of one here, for in Ruby it is a list.
    def frag_said(v) = v.type == :frag_key ? V.new("#{held(v).code}.0", :frag_said) : v
    def equal(a, b, no)
      return super unless [a, b].any? { %i[frag_key frag_said].include?(_1.type) }
      nope("a fragment's key compared with #{show([a, b].find { !%i[frag_key frag_said].include?(_1.type) }.type)}") unless [a, b].all? { %i[frag_key frag_said].include?(_1.type) }
      super(*[a, b].map { |v| V.new(frag_said(v).code, :str) }, no)
    end
    def hash_at(h, k)
      k = need(k, :key?) if h.type[1] == :frag_said && opt?(k.type)
      return super unless k.type == :frag_key || h.type[1] == :frag_said
      return super(h, frag_said(k)) if k.type == :frag_key && h.type[1] == :frag_said
      nope("a hash by fragments' keys asked by #{show(k.type)}") unless k.type == :frag_said && h.type[1] == :frag_said
      super
    end
    def cache_version(o, n, listed = false)
      return "#{listed.code}, true" if listed.is_a?(FragVersion) && (o[:version].nil? || o[:version].type == :nil)
      super
    end
    def cache_name(v, n) = v.type == :frag_key ? V.new("#{held(v).code}.0", :str) : super
  end
  class Facts
    module Asks
      def self.collection_cache_is(_app, path) = ActionView::PartialRenderer.collection_cache.equal?(Object.const_get(path))
    end
  end
  class Compiler
    prepend Fragments
  end
end
