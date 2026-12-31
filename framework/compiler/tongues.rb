module Bor
  # Templates written for one language (_motto.fr.html.erb beside _motto.html.erb). Rails takes the first there is for
  # the page's language, what that falls back on and the app's first language, and else the one for all. Which of them
  # it is, is known when the page is made; a place that cannot choose is Rails'.
  class App
    # "show.fr" is show in French: a language the app has, spelt as the app spells it.
    def tongue = @tongue ||= /\.(#{Regexp.union(I18n.available_locales.map(&:to_s))})\z/
    def tongues_of(name, format) = (@tongues_of ||= @views.keys.select { |n, _| n.match?(tongue) }.group_by { |n, f| [n.sub(tongue, ""), f] }.transform_values { |ks| ks.to_h { |n, _| [n[tongue, 1].to_sym, n] } })[[name, format]]
    # A template that has versions in other languages is given only where the language was looked at.
    def chosen(name, format)
      had, (@chosen ||= {})[[name, format]] = @chosen&.[]([name, format]), true
      yield
    ensure
      @chosen[[name, format]] = had
    end
    module Looked
      def view(name, format)
        raise Unsupported.new("the template #{name}, which has versions in other languages, where the language is not looked at") if tongues_of(name, format) && !@chosen&.[]([name, format])
        super
      end
    end
    prepend Looked
  end
  module TongueTemplates
    # The template for each of the app's languages.
    def tongue_files(path, format)
      own = @app.tongues_of(path, format) or return langs.to_h { [_1, path] }
      langs.to_h { |l| [l, [l, *(I18n.fallbacks[l] if I18n.respond_to?(:fallbacks)), I18n.default_locale].uniq.lazy.filter_map { own[_1] }.first || path] }
    end
    # Written once for each template the page may be made of; the block is given its path.
    def in_each_tongue(path, format)
      files = tongue_files(path, format)
      files = { @lang_now => files[@lang_now] } if @lang_now
      if files.values.uniq.size == 1
        at = files.values[0]
        return @app.chosen(at, format) { yield at }
      end
      flush
      files.group_by(&:last).each_with_index do |(at, ls), i|
        code, = begin
          lines { @fn.depth += 1; @app.chosen(at, format) { yield at }; @fn.depth -= 1 }
        rescue Unsupported => e
          raise if e.is_a?(Blocked) || e.is_a?(Refused)
          [["fail cx.rt.elsewhere(#{q("in this language: #{e.message}"[0, 160])})"]]
        end
        emit "#{"} else " if i.positive?}if #{ls.map { |l, _| "cx.rt.lang == #{langs.index(l)}" }.join(" || ")} {"
        @fn.lines.concat(code)
      end
      emit "}"
    end
    def partial(name, locals)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      in_each_tongue("#{dir}/_#{base}", @fn.format || "html") { |at| super("#{dir}/#{File.basename(at)[1..]}", locals) }
    end
    def partial_here(name, locals, blk)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      in_each_tongue("#{dir}/_#{base}", @fn.format || "html") { |at| super("#{dir}/#{File.basename(at)[1..]}", locals, blk) }
      V.new(".None", :nil)
    end
    # The name Rails knows a template by has no language in it.
    def for_all_tongues(path) = path.sub(@app.tongue, "")
  end
  class Compiler
    prepend TongueTemplates
  end
end
