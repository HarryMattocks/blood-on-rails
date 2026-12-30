module Bor
  # A method, a helper or a template is compiled once for all the pages for which it means the same. While one is
  # compiled, everything it asks about the page is written down: what kind of thing @title is there, which helper a name
  # stands for, whether links carry a host. For the next page the answers are compared, and when they are the same the
  # function is the same. What has no such note of its own counts as "this controller" or "this action", which is always
  # right and only shares less.
  class Fn
    def deps = @deps ||= {}
    def cls = (deps[:cls] = true; @cls)
    def action = (deps[:action] = true; @action)
    # For handing on, where what is called writes down what it asks.
    def raw_cls = @cls
    def raw_action = @action
  end

  module Share
    def note(*what) = @fn.deps[what] = true
    # The answer for another page.
    def answer_for(what, cls, action)
      case what
      when :cls then cls
      when :action then action
      else
        case what[0]
        when :ivar then @types[[:ivar, cls, what[1]]]
        when :own then own_def(cls, what[1], what[2])&.then { |k, d| [k, d.node.object_id] }
        when :cattr then class_value(cls, what[1])
        when :responds then responds_here(cls, *what[1..])
        when :links then @app.find_def(cls, :default_url_options)&.node.object_id
        when :dir then partial_dir(cls, what[1])
        when :is_action then what[1] == action.to_s
        end
      end
    end
    def own_def(cls, name, kind)
      ((@own_defs ||= {})[[cls, name, kind]] ||= begin
        c = Object.const_get(cls)
        found = if kind == :controller then (d = @app.find_def(c, name)) && [:controller, d]
                elsif c._helper_methods.include?(name) && (d = @app.find_def(c, name)) then [:controller, d]
                elsif (d = @app.find_def(c._helpers, name)) then [:view, d] end
        [found]
      end)[0]
    end
    # Plain things are alike when they read the same; an object only when it is the very one.
    def alike(v)
      case v
      when nil, true, false, String, Symbol, Numeric, Module, Regexp, ActiveSupport::Duration then Facts::Asks.tell(v)
      when Array, Set then [v.class.name, *v.map { alike(_1) }]
      when Hash then v.instance_of?(Hash) ? v.map { |k, x| [alike(k), alike(x)] } : [v.class.name, v.object_id]
      else [v.class.name, v.object_id] end
    end
    # What a class_attribute of this name holds for a controller, as something that can be compared.
    def class_value(cls, name)
      ((@class_values ||= {})[[cls, name]] ||= begin
        c = Object.const_get(cls)
        ok = c.respond_to?(name) && (c.method_defined?(name) || c.private_method_defined?(name)) && @app.class_attribute?((c.method(name).source_location rescue nil), name)
        [ok ? alike(c.public_send(name)) : nil]
      end)[0]
    end
    def responds_here(cls, name, all, view)
      c = Object.const_get(cls)
      view ? c._helper_methods.include?(name) || c._helpers.method_defined?(name) || ActionView::Base.method_defined?(name) : c.method_defined?(name) || (all && c.private_method_defined?(name))
    end
    def partial_dir(cls, name)
      Object.const_get(cls).ancestors.grep(Class).filter_map { _1.controller_path if _1.respond_to?(:controller_path) && _1.controller_path }.find { @app.view_names("#{_1}/_#{name}").any? }
    end

    # The key of a function that will do for this page: one there is already, or a new one.
    def shared_key(base, cls, action)
      list = (@shared[base] ||= [])
      hit = list.find { |_, deps, c, a| (c == cls && a == action) || deps.all? { |k, v| answer_for(k, cls, action) == v } }
      return hit[0] if hit
      key = [*base, cls, action]
      @bases_of[key] = [base, cls, action]
      key
    end
    def function(key, name, args: {}, **opts, &block)
      if @fns.key?(key)
        deps = @fn_deps[key]
        # One that is being compiled calls itself: what it asks is not known yet.
        deps ? hand_on(@fn, deps) : (@fn&.deps&.merge!({ cls: true, action: true }) if @bases_of.key?(key))
        return name
      end
      outer = @fn
      begin
        super(key, name, args:, **opts) do
          inner = @fn
          @making << inner
          block.call
        end
      ensure
        inner = @making.pop
        # Also when it could not be compiled: that hung on the same things.
        if inner && inner.key.equal?(key)
          deps = inner.deps
          hand_on(outer, deps)
          if @fns[key]
            @fn_deps[key] = deps
            if (base, cls, action = @bases_of[key])
              (@shared[base] ||= []) << [key, deps.keys.to_h { |k| [k, answer_for(k, cls, action)] }, cls, action]
            end
          end
        end
      end
      name
    end
    def hand_on(fn, deps)
      return unless fn
      deps.each_key { |k| fn.deps[k] = true }
    end
    def run(&b)
      super do
        @shared, @bases_of, @fn_deps, @making = {}, {}, {}, []
        b.call
      end
    end
  end
  class Compiler
    prepend Share
  end
end
