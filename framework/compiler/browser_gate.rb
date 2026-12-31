module Bor
  # allow_browser (actionpack, metal/allow_browser.rb): the shapes of User-Agent that browsers send are judged here
  # as Rails judges them (Rt.browser_allowed_with), against the least versions the app gives, and any other shape is
  # Rails'. A browser that is too old gets Rails' own page (406), or what the app's block or method does.
  module BrowserGate
    NIL = V.new(".None", :nil).freeze
    NAMED = %w[safari chrome firefox opera ie].freeze
    def browser_gate(filter, k)
      b = filter.binding
      versions = b.local_variable_defined?(:versions) ? b.local_variable_get(:versions) : :modern
      block = b.local_variable_defined?(:block) ? b.local_variable_get(:block) : nil
      # Rails' own answer (its 406 page), the default.
      block = nil if block.is_a?(Proc) && block.source_location&.first.to_s.end_with?("metal/allow_browser.rb")
      floors = browser_floors(versions, k)
      lambda do
        how = tmp
        emit "let #{how} = cx.rt.browser_allowed_with(#{floors.join(", ")})"
        emit "if #{how} == 2 { fail cx.rt.elsewhere(\"a browser that Rails must judge\") }"
        unless block
          emit "if #{how} == 1 { return .Some(406) }"
          next NIL
        end
        code, = lines do
          @fn.depth += 1
          if block.is_a?(Symbol)
            m = @app.find_def(k, block) or raise Unsupported.new("allow_browser's block #{block}, a method of Rails", k.name)
            call_def(m, nil, [], m.node, kind: :controller, mod: m.owner)
          else
            node, at = @app.lambda_node(block)
            with_ctx({ file: at, mod: @app.module_at(block.source_location) || k }) { scope(closed_over(block, node)) { body(node.body) } }
          end
          @fn.depth -= 1
        end
        emit "if #{how} == 1 {"
        @fn.lines.concat(code)
        emit "}"
        NIL
      end
    end
    # Safari's version and minor, Chrome's, Firefox's, Opera's: -1 for a browser the app does not name, -2 for one it
    # lets in at no version.
    def browser_floors(versions, k)
      set = versions == :modern ? { safari: 17.2, chrome: 120, firefox: 121, opera: 106, ie: false } : versions
      raise Unsupported.new("allow_browser with versions #{versions.inspect[0, 40]}", k.name) unless set.is_a?(Hash)
      set = set.transform_keys(&:to_s)
      odd = set.keys - NAMED
      raise Unsupported.new("allow_browser with a version for #{odd.join(", ")}", k.name) if odd.any?
      floor = lambda do |name, minor|
        v = set[name]
        next [-1, 0] if v.nil?
        next [-2, 0] if v == false
        major, rest = v.to_s.split(".", 2)
        ok = major.match?(/\A\d+\z/) && (rest.nil? || (minor && rest.match?(/\A\d\z/)) || rest.match?(/\A0+\z/))
        raise Unsupported.new("allow_browser with #{name} #{v}", k.name) unless ok && [Integer, Float, String].include?(v.class)
        [major.to_i, minor && rest ? rest.to_i : 0]
      end
      s, sm = floor.("safari", true)
      [s, sm, floor.("chrome", false)[0], floor.("firefox", false)[0], floor.("opera", false)[0]]
    end
  end
  class Compiler
    prepend BrowserGate
  end
end
