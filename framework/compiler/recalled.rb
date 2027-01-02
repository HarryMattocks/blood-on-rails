# frozen_string_literal: true
module Bor
  # Whether a method of the app's own may be asked of the app's Ruby and its answer kept (Recalls, below). It may when
  # everything it and what it calls reads is its arguments, constants, and files under Rails.root by a path made from
  # Rails.root: nothing of the request, the session, Current, the clock, chance, the database, ENV or the language,
  # and no state but a map or hash of the process in which it keeps its own answers. Writing to the logger is allowed.
  class Recall
    # Constants that say something of the moment, the request or the machine.
    NO_NAMES = %w[Current ENV I18n Time Date DateTime Random SecureRandom Thread Process ObjectSpace Kernel File IO Dir FileUtils Tempfile Pathname Net Socket Open3 ActiveRecord ActiveStorage ActionCable].freeze
    NO_CALLS = %i[request params session cookies flash controller response current_user t translate l localize rand srand sleep system exec fork spawn binding eval instance_eval class_eval
                  send public_send __send__ method instance_variable_get instance_variable_set now today current yesterday tomorrow ago from_now since until open gets require load].to_h { [_1, true] }.freeze
    # What reads a file, and what reads what is in one.
    FILES = %i[read binread readlines file? exist? mtime children glob each_line].to_h { [_1, true] }.freeze
    KEEPS = %i[compute_if_absent fetch_or_store fetch].to_h { [_1, true] }.freeze
    BARE = %i[raise format sprintf Integer Float String Array block_given? lambda proc].to_h { [_1, true] }.freeze
    IN_A_PAGE = %i[content_tag tag safe_join html_escape h raw class_names token_list].to_h { [_1, true] }.freeze
    OF_RAILS = %i[root env logger application].to_h { [_1, true] }.freeze
    KINDS_ASKED = %i[is_a? kind_of? instance_of?].to_h { [_1, true] }.freeze

    attr_reader :kept
    def initialize(app, helper:, text: false) = (@app, @helper, @text, @seen, @outside, @keeping = app, helper, text, [], 0, 0)
    # What a method the app adds to String may ask of itself: String's own methods, none that changes it.
    CHANGES = %i[replace << concat insert prepend clear []= force_encoding setbyte encode! unicode_normalize! squish! gsub! sub! strip! chomp! chop! tr! delete!
                 squeeze! upcase! downcase! capitalize! swapcase! lstrip! rstrip! succ! next! reverse! slice! scrub! tr_s! replace! dedup freeze].to_h { [_1, true] }.freeze

    # nil when the method may be asked, else why not. After it, `kept` says whether its answer may be kept: no file
    # is asked anything (what is in it, or whether it is there) but where the method keeps what it makes of it.
    def why(d, mod)
      return if @seen.include?(d.node)
      @seen << d.node
      ps = d.node.parameters
      return "it takes a block" if ps&.block
      was, @paths = @paths, {}
      r = look(d.node.body, mod) || (ps && look(ps, mod))
      @paths = was
      @kept = @outside.zero?
      r
    end

    private

    def look(n, mod)
      case n
      when nil then return
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode,
           Prism::InstanceVariableTargetNode, Prism::ClassVariableReadNode, Prism::ClassVariableWriteNode, Prism::ClassVariableOrWriteNode, Prism::GlobalVariableReadNode, Prism::GlobalVariableWriteNode,
           Prism::XStringNode, Prism::InterpolatedXStringNode, Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode
        return "`#{n.slice[0, 30]}` is state, or another's code"
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        return constant(n, mod)
      when Prism::LocalVariableWriteNode
        @paths[n.name] = true if path?(n.value, mod)
      when Prism::IndexOrWriteNode
        # KEPT[key] ||= ...: what stands behind it is made once for a key.
        return (look(n.receiver, mod) || args(n, mod) || keeping { look(n.value, mod) }) if n.receiver && holds?(n.receiver, mod)
      when Prism::CallNode
        return call(n, mod)
      end
      n.compact_child_nodes.each { |c| w = look(c, mod) and return w }
      nil
    end

    def keeping
      @keeping += 1
      yield
    ensure
      @keeping -= 1
    end

    def constant(n, mod)
      name = n.slice.delete_prefix("::")
      return "it reads #{name}" if NO_NAMES.include?(name.split("::").first)
      k = (@app.const(name, mod) rescue nil)
      return "it reads #{name}, a record's class" if k.is_a?(Class) && defined?(ActiveRecord::Base) && k < ActiveRecord::Base
      nil
    end

    # A constant that is a map or hash of the process.
    def holds?(n, mod)
      return false unless n.is_a?(Prism::ConstantReadNode) || n.is_a?(Prism::ConstantPathNode)
      k = (@app.const(n.slice.delete_prefix("::"), mod) rescue nil)
      k.is_a?(Hash) || (defined?(Concurrent::Map) && k.is_a?(Concurrent::Map))
    end

    # A path made from Rails.root: Rails.root itself, a constant that is such a path, what `join` makes of one, and a
    # name given one.
    def path?(n, mod)
      case n
      when Prism::LocalVariableReadNode then @paths[n.name]
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        k = (@app.const(n.slice.delete_prefix("::"), mod) rescue nil)
        k.is_a?(Pathname) && (k.to_s == Rails.root.to_s || k.to_s.start_with?("#{Rails.root}/"))
      when Prism::CallNode
        return true if n.name == :root && n.receiver&.slice == "Rails" && n.arguments.nil?
        %i[join + /].include?(n.name) && n.receiver && path?(n.receiver, mod)
      else false
      end
    end

    def call(n, mod)
      return "it asks for `#{n.name}`" if NO_CALLS[n.name]
      r = n.receiver
      # value.is_a?(SomeClass): the class says something of the value and nothing of the clock, the request or the
      # machine (`x.is_a?(Time)` is no reading of Time), where it is a class or module at the build. What is asked
      # is judged as anything else is: `Current.user.is_a?(Admin)` is a reading, by its receiver.
      if KINDS_ASKED[n.name] && r && n.block.nil? && (named = n.arguments&.arguments) && named.size == 1 &&
         named.all? { |k| (k.is_a?(Prism::ConstantReadNode) || k.is_a?(Prism::ConstantPathNode)) && (@app.const(k.slice.delete_prefix("::"), mod) rescue nil).is_a?(Module) }
        return look(r, mod)
      end
      # A file is read only by a path, and a path is made only from Rails.root (File, IO, Dir, Pathname and `open`
      # are not to be named): `read` or `children` of anything else is of a text, a hash or what a gem parsed.
      if FILES[n.name] && r && path?(r, mod)
        # (asked of a file outside where the method keeps its answer, whether it is there too: a file that goes is seen)
        @outside += 1 if @keeping.zero?
        return args(n, mod)
      end
      if r.nil? || r.is_a?(Prism::SelfNode)
        return args(n, mod) if BARE[n.name] || (@helper == true && IN_A_PAGE[n.name])
        if @text && !@app.find_def(String, n.name) && String.method_defined?(n.name)
          return CHANGES[n.name] || n.name.end_with?("!") ? "it changes the text (`#{n.name}`)" : (args(n, mod) || (n.block && look(n.block, mod)))
        end
        d = @app.find_def(mod, n.name, singleton: !@helper)
        return "it calls `#{n.name}`" unless d
        return why_of(d, mod) || args(n, mod)
      end
      if r.slice.delete_prefix("::") == "Rails"
        return OF_RAILS[n.name] ? nil : "it asks Rails for `#{n.name}`"
      end
      if (r.is_a?(Prism::ConstantReadNode) || r.is_a?(Prism::ConstantPathNode)) && (k = (@app.const(r.slice.delete_prefix("::"), mod) rescue nil)).is_a?(Module) && !k.is_a?(Class)
        # a method of a module of the app: judged as this one is; of anything else: its name says enough
        if (d = @app.find_def(k, n.name, singleton: true))
          return why_of(d, k, helper: false) || args(n, mod)
        end
      end
      # What a map of the process makes for a key is made once.
      if KEEPS[n.name] && holds?(r, mod) && n.block.is_a?(Prism::BlockNode)
        return args(n, mod) || keeping { look(n.block.body, mod) }
      end
      look(r, mod) || args(n, mod) || (n.block && look(n.block, mod))
    end

    def args(n, mod) = (n.arguments&.arguments&.each { |a| w = look(a, mod) and return w }; nil)
    def why_of(d, mod, helper: @helper)
      was_helper, @helper = @helper, helper
      return nil if @seen.include?(d.node)
      @seen << d.node
      return "it takes a block" if d.node.parameters&.block
      was, @paths = @paths, {}
      look(d.node.body, mod) || (d.node.parameters && look(d.node.parameters, mod))
    ensure
      @paths = was if was
      @helper = was_helper
    end
  end

  # A method of the app's own that reads only its arguments, constants and the app's own files (Recall), and that
  # the compiler cannot write out itself (an icon read from a file, parsed and repainted by a gem): asked of the
  # app's own Ruby, once for each set of arguments where the method keeps its own answers for the life of the
  # process, each time where it does not. A singleton method of a module of the app, or a helper of a page (asked
  # of the controller's helpers). Its arguments are plain; it gives a text, html_safe or not, or nil; anything else,
  # and an error, makes the page Rails'. Where the compiler can write the method out whole, it does.
  module Recalls
    # Everything inside is compiled, or none of it: a part left to Rails would hide that the whole could be asked.
    def or_rails(node) = @all_or_none.to_i.positive? ? yield : super
    def whole
      depth, vars, was = @fn.depth, @fn.vars.dup, @all_or_none
      @all_or_none = @all_or_none.to_i + 1
      code, v = lines { yield }
      @fn.lines.concat(code)
      v
    rescue Blocked, Refused
      raise
    rescue Unsupported, NoMethodError, TypeError, ArgumentError, NameError, KeyError => e
      raise if e.is_a?(StaticReturn)
      @fn.depth, @fn.vars = depth, vars
      nil
    ensure
      @all_or_none = was
    end
    def recall(d, mod, helper, text: false)
      (@recalls ||= {})[[d.node, helper]] ||= begin
        j = Recall.new(@app, helper:, text:)
        why = j.why(d, mod)
        why ? [false, why] : [true, j.kept]
      end
    end
    # A helper of the app's, called in a page.
    def own(n, args)
      return super unless view? && n.receiver.nil? && n.block.nil? && @all_or_none.to_i.zero? && @fn.raw_cls
      c = Object.const_get(@fn.raw_cls)
      d = c.respond_to?(:_helpers) && !(c.respond_to?(:_helper_methods) && c._helper_methods.include?(n.name)) ? @app.find_def(c._helpers, n.name) : nil
      return super unless d && d.owner.is_a?(Module) && App.name_of(d.owner)
      ok, kept = recall(d, d.owner, true)
      return super unless ok
      whole { super } || recalled("helper", @fn.raw_cls, n, args, kept) || super
    end
    # A singleton method of a module of the app.
    def class_call(me, n, args, used)
      k = me.type[1]
      return super unless k.is_a?(Module) && !k.is_a?(Class) && n.block.nil? && @all_or_none.to_i.zero? && App.name_of(k) && (d = @app.find_def(k, n.name, singleton: true))
      ok, kept = recall(d, k, false)
      return super unless ok
      whole { super } || recalled("singleton", App.name_of(k), n, args, kept) || super
    end
    # A question the app adds to String (lib/.../string.rb: def all_emoji?), asked of the text: true or false, and
    # anything else makes the page Rails'.
    def typed_call(me, n, args, used)
      if me.type == :str && n.name.end_with?("?") && n.block.nil? && @all_or_none.to_i.zero? && (d = @app.find_def(String, n.name)) && d.owner == String && !d.file.start_with?("/", "vendor/")
        ok, kept = recall(d, String, false, text: true)
        got = ok && recalled("text", "String", n, args, kept, me: held(settle(me)), yes_no: true)
        return got if got
      end
      super
    end
    # The question, and its answer as what it is: nothing, a text, or a text that is html_safe.
    def recalled(how, on, n, args, kept, me: nil, yes_no: false)
      plain, named = args.partition { !_1.is_a?(Prism::KeywordHashNode) }
      return nil if plain.any? { _1.is_a?(Prism::SplatNode) || _1.is_a?(Prism::BlockArgumentNode) } || named.size > 1
      pairs = named[0] ? named[0].elements : []
      return nil unless pairs.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
      to_json = Prism.parse("x.to_json").value.statements.body[0]
      said = lambda do |node|
        v = settle(expr(node))
        return nil unless recall_plain?(v.type)
        v.type == :nil ? from_ruby("null") : settle(typed_call(held(v), to_json, [], true) || (return nil))
      end
      given = ["["]
      if me then given << settle(typed_call(me, to_json, [], true) || (return nil)) end
      plain.each_with_index { |a, i| given << "," if i.positive? || me; given << (said.(a) || (return nil)) }
      given << "]"
      words = ["{"]
      pairs.each_with_index { |a, i| words << "#{"," if i.positive?}#{JSON.generate(a.key.unescaped)}:"; words << (said.(a.value) || (return nil)) }
      words << "}"
      text_of = ->(parts) { settle(V.new(nil, :str, nil, parts.map { _1.is_a?(String) ? from_ruby(_1) : _1 })) }
      a, b = text_of.(given), text_of.(words)
      got = hold("cx.rt.#{kept ? "ask" : "ask_each"}(\"own\", [#{text(how)}, #{text(on)}, #{text(n.name.to_s)}, #{a.code}, #{b.code}])?", :str)
      return hold("cx.rt.said_yes(#{got.code})?", :bool) if yes_no
      t = [:nil, :str, :safe].reduce { |x, y| union(x, y) }
      out = tmp
      emit "let #{out}: #{blood(t)} = #{coerce(V.new(".None", :nil), t, n).code}"
      words_of = hold("cx.rt.said_text(#{got.code})", :str)
      emit "if cx.rt.said_kind(#{got.code}) == 1 { #{out} = #{coerce(V.new(words_of.code, :str), t, n).code} }"
      emit "if cx.rt.said_kind(#{got.code}) == 2 { #{out} = #{coerce(V.new(words_of.code, :safe), t, n).code} }"
      V.new(out, t)
    end
    def recall_plain?(t) = %i[nil bool int float str safe].include?(t) || ((arr?(t) || opt?(t)) && recall_plain?(t[1])) || (hash?(t) && %i[str safe].include?(t[1]) && recall_plain?(t[2]))
  end
  class Compiler
    prepend Recalls
  end
end
