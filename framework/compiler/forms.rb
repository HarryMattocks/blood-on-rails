module Bor
  # Form helpers and field tags, written as Action View writes them: the same attributes in the same order. Stands in
  # front of web.rb and pages.rb.
  module Forms
    NIL = V.new(".None", :nil)

    # ---------- names and ids ----------

    # sanitize_to_id: what Rails makes of a field's name for its id.
    def tag_id(name) = name.to_s.delete("]").tr("^-a-zA-Z0-9:.", "_")
    # The id of a form's field: the form's name and the field's, each made plain.
    def field_id(sc, attr, value = nil)
      base = sc ? "#{sc.to_s.gsub(/\]\[|[^-a-zA-Z0-9:.]/, "_").delete_suffix("_")}_#{attr.to_s.delete_suffix("?")}" : attr.to_s.delete_suffix("?")
      value.nil? ? base : "#{base}_#{value.to_s.gsub(/[\s.]/, "_").gsub(/[^-[[:word:]]]/, "").downcase}"
    end
    def name_of_tag(node, n)
      v = expr(node)
      v.lit.is_a?(String) || v.lit.is_a?(Symbol) ? v.lit.to_s : nope("`#{n.name}` with a name that is worked out", n)
    end
    # A tag whose attributes are a hash that options are laid over, as `tag :input, {...}.update(options)` does.
    def void_tag(name, first, opts)
      h = first.dup
      opts.each { |k, v| h[k.to_sym] = v }
      page "<#{name}"
      attrs(h)
      page " />"
    end
    def tag_options(args, from) = args[from..].to_a.last.is_a?(Prism::KeywordHashNode) || args[from..].to_a.last.is_a?(Prism::HashNode) ? expr(args.last).lit.dup : {}
    def plain_args(args) = args.reject { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::HashNode) }

    # ---------- field tags ----------

    INPUT_TAGS = { text_field_tag: "text", hidden_field_tag: "hidden", search_field_tag: "search", email_field_tag: "email", url_field_tag: "url", telephone_field_tag: "tel", phone_field_tag: "tel",
                   password_field_tag: "password", number_field_tag: "number", date_field_tag: "date", color_field_tag: "color", time_field_tag: "time", range_field_tag: "range" }
    INPUT_TAGS.each do |helper, type|
      define_method(:"write_tag_#{helper}") do |n, args, _block|
        pos = plain_args(args)
        nope("`#{helper}` with #{pos.size} arguments", n) unless (1..2).cover?(pos.size)
        name = expr(pos[0])
        o = tag_options(args, pos.size)
        # A name that is worked out: its id is made from it then, unless one is given.
        if name.lit.is_a?(String) || name.lit.is_a?(Symbol) then name, id = name.lit.to_s, tag_id(name.lit)
        else
          name = held(settle(need(name, :to_s)))
          nope("`#{n.name}` named by #{show(name.type)}", n) unless %i[str sym].include?(name.type)
          id = o.key?(:id) ? NIL : hold("cx.rt.tag_id(#{name.code})", :str)
        end
        nope("`#{helper}` with #{(o.keys & %i[in within]).join(", ")}", n) if (o.keys & %i[in within]).any?
        # hidden_field_tag: Rails adds autocomplete="off" after what the page gave, where the app has it say so.
        o = o.merge(autocomplete: from_ruby("off")) if type == "hidden" && hidden_end.include?("autocomplete") && !o.key?(:autocomplete)
        void_tag("input", { type:, name:, id:, value: pos[1] ? expr(pos[1]) : NIL }, o)
      end
    end
    def write_tag_file_field_tag(n, args, _block)
      pos = plain_args(args)
      name = name_of_tag(pos[0], n)
      o = tag_options(args, 1)
      many = o[:multiple] && (o[:multiple].lit == true || nope("file_field_tag with multiple: that is worked out", n))
      void_tag("input", { type: "file", name: many ? "#{name}[]" : name, id: tag_id(name) }, o)
    end
    def write_tag_text_area_tag(n, args, _block)
      pos = plain_args(args)
      o = tag_options(args, pos.size)
      nope("text_area_tag with size: or escape:", n) if (o.keys & %i[size escape]).any?
      name = expr(pos[0])
      # A name that is worked out: its id is made from it when the page runs, unless one is given.
      if name.lit.is_a?(String) || name.lit.is_a?(Symbol) then name, id = name.lit.to_s, tag_id(name.lit)
      else
        name = held(settle(need(name, :to_s)))
        nope("text_area_tag named by #{show(name.type)}", n) unless %i[str sym].include?(name.type)
        id = o.key?(:id) ? NIL : hold("cx.rt.tag_id(#{name.code})", :str)
      end
      page "<textarea"
      attrs({ name:, id: }.merge(o))
      page ">\n"
      write(expr(pos[1])) if pos[1]
      page "</textarea>"
    end
    alias write_tag_textarea_tag write_tag_text_area_tag
    def write_tag_check_box_tag(n, args, _block) = tick_tag("checkbox", n, args)
    alias write_tag_checkbox_tag write_tag_check_box_tag
    def write_tag_radio_button_tag(n, args, _block) = tick_tag("radio", n, args)
    def tick_tag(type, n, args)
      pos = plain_args(args)
      name = expr(pos[0])
      # A name that is worked out: the id is made from it when the page runs.
      plain = ->(x) { hold("cx.rt.tag_id(#{settle(V.new(nil, :str, nil, [x])).code})", :str) }
      if name.lit.is_a?(String) || name.lit.is_a?(Symbol) then name = name.lit.to_s
      else
        name = held(settle(need(name, :to_s)))
        nope("`#{n.name}` named by #{show(name.type)}", n) unless %i[str sym].include?(name.type)
      end
      o = tag_options(args, pos.size)
      value = pos[1] ? expr(pos[1]) : (type == "radio" ? nope("radio_button_tag without a value", n) : from_ruby("1"))
      id = if type != "radio" then name.is_a?(String) ? tag_id(name) : plain.(name)
      # An id that is given takes the place of the one made of the name and the value.
      elsif o.key?(:id) then ""
      elsif !name.is_a?(String)
        value = held(settle(value)) if value.lit.nil?
        V.new(nil, :str, nil, [plain.(name), "_", value.lit.nil? ? plain.(value) : tag_id(value.lit)])
      elsif value.lit.nil?
        # The value is known when the page runs: its part of the id is made plain then, as the name's is here.
        value = held(settle(value))
        V.new(nil, :str, nil, ["#{tag_id(name)}_", hold("cx.rt.tag_id(#{settle(V.new(nil, :str, nil, [value])).code})", :str)])
      else "#{tag_id(name)}_#{tag_id(value.lit)}" end
      on = pos[2] ? expr(pos[2]) : o.delete(:checked)
      h = { type:, name:, id:, value: }.merge(o)
      page "<input"
      attrs(h)
      if on
        c = truth(settle(on))
        if c == "true" then page " checked=\"checked\"" elsif c != "false"
          emit "if #{c} {"
          page " checked=\"checked\""
          emit "}"
        end
      end
      page " />"
    end
    def write_tag_label_tag(n, args, block)
      pos = plain_args(args)
      name = pos[0] ? name_of_tag(pos[0], n) : nil
      o = tag_options(args, pos.size)
      o[:for] = tag_id(name) unless name.to_s.empty? || o.key?(:for)
      page "<label"
      attrs(o)
      page ">"
      if block then block_content(block) elsif pos[1] then write_node(pos[1]) else page(ERB::Util.html_escape(name.to_s.humanize)) end
      page "</label>"
    end
    def write_tag_submit_tag(n, args, _block)
      pos = plain_args(args)
      value = pos[0] ? expr(pos[0]) : from_ruby("Save changes")
      void_tag("input", { type: "submit", name: "commit", value: }, with_disable(tag_options(args, pos.size), value, n))
    end
    # data-disable-with: the button's own words, unless the app says otherwise.
    def with_disable(o, value, n)
      return o unless ActionView::Base.automatically_disable_submit_tag
      data = o[:data]
      nope("a submit with data: that is worked out", n) if data && data.type != :options
      nope("a submit with its own disable_with", n) if o.key?(:"data-disable-with") || data&.lit&.key?(:disable_with)
      o.merge(data: V.new(nil, :options, (data ? data.lit : {}).merge(disable_with: value)))
    end
    def write_tag_button_tag(n, args, block)
      pos = plain_args(args)
      o = tag_options(args, pos.size)
      page "<button"
      attrs({ name: "button", type: "submit" }.merge(o))
      page ">"
      if block then block_content(block) elsif pos[0] then write_node(pos[0]) else page("Button") end
      page "</button>"
    end

    # ---------- choices ----------

    # What a select offers, as [text, value] pairs the compiler holds, or a list of the program to go through.
    def choices_of(node, n)
      v = expr(node)
      pair = lambda do |e|
        if e.parts && e.parts[0] == :list
          nope("a choice with options of its own", n) if e.parts[1].size != 2
          e.parts[1].map { settle(_1) }
        elsif e.lit.is_a?(Array)
          nope("a choice with options of its own", n) if e.lit.size != 2
          e.lit.map { from_ruby(_1) || nope("a choice that is #{_1.class}", n) }
        else [e, e].map { settle(_1) } end
      end
      return [:fixed, v.lit.map { |k, x| [from_ruby(k.to_s), settle(x)] }] if v.type == :options
      return [:fixed, v.parts[1].map(&pair)] if v.parts && v.parts[0] == :list
      return [:fixed, v.lit.map { pair.(from_ruby(_1) || nope("a choice that is #{_1.class}", n)) }] if v.lit.is_a?(Array)
      return [:fixed, []] if v.type == [:arr, :nil]
      v = settle(v)
      # No list at all offers nothing.
      v = hold("(match #{v.code} { .Some(l) => l, .None => #{new_list(v.type[1][1]).code} })", v.type[1]) if opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :arr
      # A hash made while the page is (types.invert): each pair is a choice, its key the text and its value the value.
      v = settle(expr(Prism.parse("x.to_a").value.statements.body[0].copy(receiver: given(v, node)))) if v.type.is_a?(Array) && v.type[0] == :hash
      nope("the choices of a select as #{show(v.type)}", n) unless v.type.is_a?(Array) && v.type[0] == :arr
      t = v.type[1]
      ok = ->(x) { x = bare(x); %i[str safe sym int].include?(x) || (x.is_a?(Array) && x[0] == :enum) }
      pairs = t.is_a?(Array) && t[0] == :arr && ok.(t[1]) # [[text, value], ...] made while the page is: a list of lists
      nope("the choices of a select as #{show(v.type)}", n) unless ok.(t) || pairs || (t.is_a?(Array) && t[0] == :tup && t[1].size == 2 && t[1].all?(&ok))
      [:list, held(v)]
    end
    def as_word(v)
      v = to_text(settle(v))
      return hold("(if #{v.code} { #{text("true")} } else { #{text("false")} })", :str) if v.type == :bool
      nope("a choice or a chosen value that is #{show(v.type)}") unless %i[int sym str safe].include?(v.type)
      v.type == :int ? settle(V.new(nil, :str, nil, [v])) : v.type == :sym ? V.new(v.code, :str, v.lit&.to_s) : v
    end
    # The options of a select, one to a line. `chosen` says for a value whether it is the one selected: a test, or nil.
    def write_options(choices, chosen)
      one = lambda do |text, value|
        page "<option"
        if (c = chosen&.call(value)) && c != "false"
          emit "if #{c} {" unless c == "true"
          page " selected=\"selected\""
          emit "}" unless c == "true"
        end
        page " value=\""
        write(as_word_opt(value))
        page "\">"
        write(as_word_opt(text))
        page "</option>"
      end
      if choices[0] == :fixed
        choices[1].each_with_index { |(text, value), i| page "\n" if i.positive?; one.(text, value) }
      else
        list = choices[1]
        t = list.type[1]
        i, x = tmp, tmp
        code, = lines do
          @fn.depth += 1
          emit "if #{i} > 0 { cx.rt.lit(\"\\n\") }"
          if t.is_a?(Array) && t[0] == :tup then one.(V.new("#{tuples(t[1])}[#{x}.to_u64()].0", t[1][0]), V.new("#{tuples(t[1])}[#{x}.to_u64()].1", t[1][1]))
          elsif t.is_a?(Array) && t[0] == :arr
            # Its first is the text and its last the value, as Rails takes a pair.
            inner = "#{arrays(t[1])}[#{x}.to_u64()]"
            emit "if #{inner}.len() != 2 { fail cx.rt.elsewhere(\"a choice that is no pair of a text and a value\") }"
            one.(hold("#{inner}[0]", t[1]), hold("#{inner}[1]", t[1]))
          else one.(V.new(x, t), V.new(x, t)) end
          @fn.depth -= 1
        end
        emit "for #{i} in 0..#{slot(arrays(t), list)}.len() {"
        emit "let #{x} = #{slot(arrays(t), list)}[#{i}]"
        @fn.lines.concat(code)
        emit "}"
      end
    end
    # Whether a choice is the one a value names: as texts, as Rails compares them.
    def chooser(selected)
      return nil if selected.nil? || selected.type == :nil
      sel = settle(selected)
      nope("a select whose chosen value is #{show(sel.type)}") if sel.type.is_a?(Array) && !opt?(sel.type) && sel.type[0] != :enum
      sel = held(as_word_opt(sel))
      ->(value) { equal(sel, as_word_opt(value), false).code }
    end
    def as_word_opt(v)
      return as_word(v) unless opt?(v.type)
      v = held(v)
      x = tmp
      code, w = lines { as_word(V.new(x, v.type[1])) }
      r = tmp
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{v.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = .Some(#{w.code})"
      emit "}"
      V.new(r, [:opt, :str])
    end
    # options_for_select(choices, selected)
    def do_options_for_select(n, args)
      nope("options_for_select with #{args.size} arguments", n) unless (1..2).cover?(args.size)
      sel = args[1] && expr(args[1])
      nope("options_for_select with selected: or disabled:", n) if sel && sel.type == :options
      nope("options_for_select with several chosen", n) if sel && sel.type.is_a?(Array) && sel.type[0] == :arr
      choices = choices_of(args[0], n)
      capture { write_options(choices, chooser(sel)) }
    end
    def write_tag_options_for_select(n, args, _block) = write(do_options_for_select(n, args))
    # The line that offers nothing: include_blank, and prompt where nothing is chosen yet.
    def blank_option(o, n, newline)
      b = o.delete(:include_blank)
      if b && !(b.type == :bool && b.lit == false)
        if b.lit == true || b.lit.is_a?(String)
          page(b.lit == true ? "<option value=\"\" label=\" \"></option>" : "<option value=\"\">#{ERB::Util.html_escape(b.lit)}</option>")
        else
          # A text the program works out (one of each language): written as the page writes any text.
          nope("include_blank that is #{show(b.type)}", n) unless %i[str safe].include?(b.type)
          page "<option value=\"\">"
          write(b)
          page "</option>"
        end
        page "\n" if newline
      end
    end
    def prompt_text(p, n)
      return nil if p.nil? || (p.type == :bool && p.lit == false) || p.type == :nil
      nope("a prompt that is worked out", n) unless p.lit == true || p.lit.is_a?(String) || p.lit.is_a?(Symbol)
      p.lit.is_a?(String) ? p.lit : I18n.with_locale(t_lang) { p.lit == true ? I18n.t("helpers.select.prompt", default: "Please select") : I18n.t(p.lit) }
    end
    def write_tag_select_tag(n, args, _block)
      pos = plain_args(args)
      name = name_of_tag(pos[0], n)
      o = tag_options(args, pos.size)
      many = o[:multiple] && (o[:multiple].lit == true || nope("select_tag with multiple: that is worked out", n))
      prompt = prompt_text(o.delete(:prompt), n)
      inner = o.dup
      blank = inner.key?(:include_blank) ? { include_blank: inner.delete(:include_blank) } : {}
      page "<select"
      attrs({ name: many ? "#{name}[]" : name, id: tag_id(name) }.merge(inner))
      page ">"
      page "<option value=\"\">#{ERB::Util.html_escape(prompt)}</option>" if prompt
      blank_option(blank, n, false)
      if pos[1]
        tags = settle(expr(pos[1]))
        nope("select_tag with choices that are #{show(tags.type)}: options_for_select makes them", n) unless tags.type == :safe || tags.type == [:opt, :safe] || tags.type == :nil
        write(tags)
      end
      page "</select>"
    end

    # ---------- a form's own fields ----------

    def form_field(form, n, args, block)
      _, cls, sc, = form.type
      obj = cls && V.new(form.code, [:obj, cls])
      case n.name
      when :select then return form_select(form, n, args, block)
      when :date_field, :datetime_field, :datetime_local_field then return form_moment(form, n, args)
      when :radio_button then return form_radio(form, n, args)
      when :file_field then return form_file(form, n, args)
      when :fields_for, :fields then return form_inside(form, n, args, block)
      end
      # Inside fields_for the form's name has brackets: an id is made plain of them, a name keeps them.
      return super unless sc.to_s.include?("[") && args[0]
      was, @pending = @pending, nil
      code, = lines { super }
      plain = field_id(sc, "x").delete_suffix("x")
      raw = q("#{sc}_")[1..-2]
      code = code.map { |l| l.gsub("id=\\\"#{raw}", "id=\\\"#{plain}").gsub("for=\\\"#{raw}", "for=\\\"#{plain}") }
      @pending = was
      flush
      @fn.lines.concat(code)
      _ = obj
      NIL
    end
    # What the form's record has for a field: its column, or what it answers to the name.
    def field_value(form, name)
      _, cls, = form.type
      return nil unless cls
      obj = V.new(form.code, [:obj, cls])
      (k = cols(cls).find { _1.name == name }) && !@app.find_def(cls, name.to_sym) ? V.new("#{rec(obj)}.c_#{name}", [:opt, col_type(cls, k)]) : obj_call(obj, call_named(name), [], true)
    end
    def field_name(n, args) = spelled(expr(args[0])) || nope("form.#{n.name} of a name that is worked out", n)
    def record_of(form) = form.type[1] && V.new(form.code, [:obj, form.type[1]])

    # form.select(:kind, choices, { include_blank: true }, class: "x")
    def form_select(form, n, args, block)
      nope("form.select with a block", n) if block
      _, _cls, sc, = form.type
      name = field_name(n, args)
      nope("form.select without choices", n) unless args[1]
      hashes = args[2..].to_a.map { |a| a.is_a?(Prism::KeywordHashNode) || a.is_a?(Prism::HashNode) ? expr(a).lit.dup : nope("form.select with #{a.slice[0, 30]}", n) }
      o, html = hashes[0] || {}, hashes[1] || {}
      nope("form.select with #{(o.keys - %i[include_blank prompt selected]).join(", ")}", n) if (o.keys - %i[include_blank prompt selected]).any?
      nope("form.select of several", n) if html.key?(:multiple)
      value = o.key?(:selected) ? o.delete(:selected) : field_value(form, name)
      choices = choices_of(args[1], n)
      prompt = prompt_text(o.delete(:prompt), n)
      wrap(record_of(form), name) do
        page "<select"
        # (a name or an id the page gives stands where it was given, in place of the field's own)
        attrs(html.merge({ name: sc ? "#{sc}[#{name}]" : name, id: field_id(sc, name) }.reject { |k, _| html.key?(k) }))
        page ">"
        if prompt
          # A prompt stands only where nothing is chosen yet.
          c = value.nil? || value.type == :nil ? "true" : blank(settle(value))
          emit "if #{c} {" unless c == "true"
          page "<option value=\"\">#{ERB::Util.html_escape(prompt)}</option>\n" unless c == "false"
          emit "}" unless c == "true"
        end
        blank_option(o, n, true)
        write_options(choices, chooser(value))
        page "</select>"
      end
    end
    MOMENTS = { date_field: ["date", "%Y-%m-%d"], datetime_field: ["datetime-local", "%Y-%m-%dT%H:%M:%S"], datetime_local_field: ["datetime-local", "%Y-%m-%dT%H:%M:%S"] }
    # form.date_field(:day), form.datetime_field(:starts_at): the value as the browser's own field reads it.
    def form_moment(form, n, args)
      _, _cls, sc, = form.type
      type, format = MOMENTS[n.name]
      name = field_name(n, args)
      o = options_of(args)
      if o.key?(:include_seconds)
        secs = o.delete(:include_seconds)
        nope("form.#{n.name} with include_seconds: that is worked out", n) unless [true, false].include?(secs.lit)
        format = format.delete_suffix(":%S") unless secs.lit || type == "date"
      end
      %i[min max].each do |k|
        next unless o[k]
        if o[k].lit.is_a?(String)
          o[k] = from_ruby((DateTime.parse(o[k].lit).strftime(format) rescue nope("form.#{n.name} with #{k}: #{o[k].lit}", n)))
        else
          # A day or a moment worked out by the page (min: Date.current): written as the field's own value is.
          given = settle(o[k])
          nope("form.#{n.name} with #{k}: #{show(given.type)}", n) unless %i[date time ztime].include?(bare(given.type))
          o[k] = moment_text(given, format, n) || nope("form.#{n.name} with #{k}: that is worked out", n)
        end
      end
      value = o.key?(:value) ? o.delete(:value) : field_value(form, name)
      shown = moment_text(value, format, n)
      wrap(record_of(form), name) do
        page "<input"
        attrs(o)
        attr("value", shown) if shown
        page " type=\"#{type}\" name=\"#{sc ? "#{sc}[#{name}]" : name}\" id=\"#{field_id(sc, name)}\" />"
      end
    end
    def moment_text(value, format, n)
      return nil if value.nil? || value.type == :nil
      value = settle(value)
      one = lambda do |x|
        case x.type
        when :date then settle(clock(V.new("(#{x.code} * 86_400_000_000)", :time), format, n))
        when :time then settle(clock(x, format, n))
        else nope("form.#{n.name} of #{show(x.type)}", n) end
      end
      return one.(value) unless opt?(value.type)
      value = held(value)
      x, r = tmp, tmp
      code, w = lines { one.(V.new(x, value.type[1])) }
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{value.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = .Some(#{w.code})"
      emit "}"
      V.new(r, [:opt, :str])
    end
    # form.radio_button(:kind, "expense")
    def form_radio(form, n, args)
      _, _cls, sc, = form.type
      name = field_name(n, args)
      tag = args[1] && expr(args[1])
      nope("form.radio_button with a value that is worked out", n) unless tag && (tag.lit.is_a?(String) || tag.lit.is_a?(Symbol) || tag.lit.is_a?(Integer) || tag.lit == true || tag.lit == false)
      o = options_of(args)
      on = o.key?(:checked) ? truth(settle(o.delete(:checked))) : chooser(field_value(form, name))&.call(from_ruby(tag.lit.to_s))
      wrap(record_of(form), name) do
        page "<input"
        attrs(o)
        page " type=\"radio\" value=\"#{ERB::Util.html_escape(tag.lit.to_s)}\""
        if on && on != "false"
          emit "if #{on} {" unless on == "true"
          page " checked=\"checked\""
          emit "}" unless on == "true"
        end
        page " name=\"#{sc ? "#{sc}[#{name}]" : name}\" id=\"#{field_id(sc, name, tag.lit)}\" />"
      end
    end
    # form.file_field(:photo): the field alone. That the form sends files is said on the form (write_tag_form_with).
    def form_file(form, n, args)
      _, _cls, sc, = form.type
      name = field_name(n, args)
      o = options_of(args)
      many = o[:multiple] && (o[:multiple].lit == true || nope("form.file_field with multiple: that is worked out", n))
      nope("form.file_field with direct_upload: or include_hidden:", n) if (o.keys & %i[direct_upload include_hidden]).any?
      full = "#{sc ? "#{sc}[#{name}]" : name}#{"[]" if many}"
      # Where the app has Rails send an empty value with a field for several files (Active Storage turns that on), so
      # that choosing none is still told.
      if many
        facts.same(["file_hidden"], "what goes before a field for several files")
        hidden, quiet = Facts::Asks.file_hidden(nil)
        wrap(record_of(form), name) { page "<input name=\"#{full}\" type=\"hidden\" value=\"\"#{" autocomplete=\"off\"" unless quiet} />" } if hidden
      end
      wrap(record_of(form), name) do
        page "<input"
        attrs(o)
        page " type=\"file\" name=\"#{full}\" id=\"#{field_id(sc, name)}\" />"
      end
    end
    # form.fields_for(:more) { |f| ... }: fields under a name of their own inside the form's.
    def form_inside(form, n, args, block)
      _, cls, sc, = form.type
      nope("form.#{n.name} without a block", n) unless block
      name = field_name(n, args)
      rest = plain_args(args[1..])
      nope("form.#{n.name} with options", n) if args[1..].size != rest.size
      nope("form.#{n.name} of #{name}, which the model takes as nested attributes", n) if cls && @app.model(cls).respond_to?(:nested_attributes_options) && @app.model(cls).nested_attributes_options.key?(name.to_sym)
      obj = rest[0] && need(settle(expr(rest[0])), :to_model)
      nope("form.#{n.name} of #{show(obj.type)}", n) if obj && !(obj.type.is_a?(Array) && obj.type[0] == :obj)
      inner = V.new(obj&.code, [:form, obj&.type&.[](1), sc ? "#{sc}[#{name}]" : name, obj&.type])
      block_content(block, [inner])
    end
    def write_tag_fields_for(n, args, block) = form_inside(V.new(nil, [:form, nil, nil, nil]), n, args, block)
    alias write_tag_fields write_tag_fields_for

    # A form with a file field says that it sends files. Rails learns that from the field; here the block is read first.
    def write_tag_form_with(n, args, block)
      names = block.is_a?(Prism::BlockNode) && block.parameters.is_a?(Prism::BlockParametersNode) ? block.parameters.parameters&.requireds.to_a.filter_map { _1.name if _1.respond_to?(:name) } : []
      files = false
      walk = ->(x) { files ||= x.is_a?(Prism::CallNode) && x.name == :file_field && x.receiver.is_a?(Prism::LocalVariableReadNode) && names.include?(x.receiver.name); x.compact_child_nodes.each(&walk) }
      walk[block.body] if names.any? && block.body
      return super unless files && args[0]
      o = expr(args[0])
      return super unless o.type == :options && !o.lit.key?(:multipart) && !o.lit.key?(:enctype) && !(o.lit[:html]&.type == :options)
      super(n, [Given.new(V.new(nil, :options, o.lit.merge(enctype: from_ruby("multipart/form-data"))), args[0].location), *args[1..]], block)
    end
  end
  class Compiler
    prepend Forms
  end
  module Facts::Asks
    module_function
    def file_hidden(_app) = [!!ActionView::Helpers::FormHelper.multiple_file_field_include_hidden, !!ActionView::Base.remove_hidden_field_autocomplete]
  end
end
