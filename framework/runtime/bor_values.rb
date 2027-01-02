# Answers the compiled routes when they need one value that only the app's own gems can give: a text read by the HTML
# parser. Loaded by `bor server` into the app's server (ruby -r); in any other process it does nothing. The questions
# are the few kinds below and nothing else, and come over a socket in a folder only the app's user can open.
if ENV["BOR_VALUES"]
  module BorValues
    KINDS = {
      # strip_tags(text)
      "strip" => ->(text) { ActionController::Base.helpers.strip_tags(text) },
      # Nokogiri::HTML5.fragment(html).text, after the elements some selectors find are taken out
      "text" => ->(html, *without) {
        part = Nokogiri::HTML5.fragment(html)
        without.each { |found| part.css(found).each(&:remove) }
        part.text
      },
      # Loofah.html5_fragment(html).scrub!(:prune).text(encode_special_chars: false)
      "loofah" => ->(html, how = nil) {
        part = Loofah.html5_fragment(html)
        part.scrub!(how.to_sym) if how
        part.text(encode_special_chars: false)
      },
      # sanitize(html, scrubber: TheApps.new)
      "scrub" => ->(html, name, locale) {
        k = Object.const_get(name)
        raise ArgumentError, name unless k.is_a?(Class) && k <= Loofah::Scrubber
        I18n.with_locale(locale) { ActionController::Base.helpers.sanitize(html, scrubber: k.new) }
      },
      # What Action Text makes of the HTML it has stored: the HTML again, or its words. One with an attachment in it is
      # looked up in the database, so it is no value of the text alone.
      "rich_html" => ->(html) { BorValues.rich(html).to_html },
      "rich_words" => ->(html) { BorValues.rich(html).to_plain_text },
      # Its fragment's words, attachments as they stand; and how many elements of a name (find_all) it has
      "rich_fragment_words" => ->(html) { BorValues.rich(html).fragment.to_plain_text },
      "rich_found" => ->(html, tag) { BorValues.rich(html).fragment.find_all(tag).size.to_s },
      # number_to_human_size(bytes): the app's own words for the units, in the page's language
      "human_size" => ->(bytes, locale) { I18n.with_locale(locale) { ActiveSupport::NumberHelper.number_to_human_size(Integer(bytes, 10)) } },
      # "person".pluralize, "people".singularize: by the app's own inflections, in English as these are without a language
      "inflect" => ->(how, word) {
        raise ArgumentError, how unless %w[pluralize singularize].include?(how)
        word.public_send(how)
      },
      # sanitize(html), with the app's own lists of tags and attributes or without
      "sanitize" => ->(html, tags = "", attributes = "") {
        o = {}
        o[:tags] = tags.split(" ") unless tags.empty?
        o[:attributes] = attributes.split(" ") unless attributes.empty?
        ActionController::Base.helpers.sanitize(html, o)
      }
    }.freeze

    # What a method of the app's own gives for plain arguments, where the compiler has judged that it reads nothing
    # but them, constants and the app's own files (compiler/recalled.rb): a singleton method of a module, or a helper
    # asked of a controller's helpers. "n" for nil, "t" and the text, "s" and the text where it is html_safe; what is
    # no text makes the page Rails', and so does an error (Rails then raises it where the app can see it).
    def self.own(how, on, method, given, named)
      args = JSON.parse(given)
      words = how == "params" ? {} : JSON.parse(named).transform_keys(&:to_sym)
      if how == "text"
        # A question the app adds to String, asked of the text itself: true or false.
        raise ArgumentError, method unless method.end_with?("?") && String.instance_method(method).owner == String
        said = args.shift.public_send(method, *args, **words)
        raise TypeError, said.class.name unless said == true || said == false
        return said ? "y" : "f"
      end
      if how == "params"
        # A method of a controller that reads nothing but what it is given (recalled.rb), given the request's
        # parameters: as Rails holds them, filtered as the request filters them, less the names the app leaves out.
        k = Object.const_get(on)
        raise ArgumentError, on unless k.is_a?(Class) && k <= ActionController::Metal
        spec = JSON.parse(named)
        held = ActiveSupport::HashWithIndifferentAccess.new(args)
        held = ActiveSupport::ParameterFilter.new(Rails.application.env_config["action_dispatch.parameter_filter"] || []).filter(held) if spec["filtered"]
        held = held.except(*spec["except"]) if spec["except"]&.any?
        said = k.instance_method(method).bind_call(k.allocate, held)
        return "n" if said.nil?
        raise TypeError, said.class.name unless said.is_a?(Hash)
        # (as plain JSON: what is written of it later is escaped there, as Rails escapes it)
        return "j" + JSON.generate(said.as_json)
      end
      who = how == "helper" ? Object.const_get(on).helpers : Object.const_get(on)
      said = who.public_send(method, *args, **words)
      return "n" if said.nil?
      raise TypeError, said.class.name unless said.is_a?(String)
      (said.html_safe? ? "s" : "t") + said.to_str
    end

    # What a gem says of this one request: asked with the headers of the request that the gem reads, each time anew,
    # and never kept. Each is the gem's own public way of saying it, in the surroundings its Rack middleware would
    # have made before the app ran; nothing of the gem is written out here. A name, the headers it may be given,
    # and what is asked.
    WITH_HEADERS = {
      # Sentry.get_trace_propagation_meta: the tags of a page that name the request's trace. Sentry's middleware
      # gives each request a hub of its own and a new scope, and goes on with a trace that came in (sentry-trace,
      # baggage); so here, for the one question, and the scope is dropped after it.
      "sentry_meta" => [ %w[sentry-trace baggage], ->(env) {
        next "" unless Sentry.initialized?
        Sentry.clone_hub_to_current_thread
        Sentry.with_scope do |scope|
          scope.clear_breadcrumbs
          scope.set_rack_env(env)
          Sentry.continue_trace(env)
          Sentry.get_trace_propagation_meta
        end
      } ]
    }.freeze
    def self.with_headers(name, *pairs)
      may, ask = WITH_HEADERS.fetch(name)
      env = pairs.each_slice(2).to_h do |header, value|
        raise ArgumentError, header unless may.include?(header)
        [ "HTTP_#{header.upcase.tr("-", "_")}", value ]
      end
      Rails.application.executor.wrap { ask.call(env) }.to_str
    end

    # A call on an object of a gem that a constant of the app holds (REDIS.lpush(key, text)): made here, by the app's
    # own gem with the app's own settings, once for each time it is asked. The answer is "k" and the JSON of what the
    # call gave, where that is plain (nothing, true or false, a number, a text, lists and hashes of those) or is not
    # wanted; "o" where it is wanted and is not plain; "e" and the error's class, its message and every class above
    # it, where the call raised.
    def self.call(name, method, given, wanted)
      raise ArgumentError, name unless name.match?(/\A[A-Z]\w*(::[A-Z]\w*)*\z/) && method.match?(/\A[a-z_]\w*[?!]?\z/)
      on = Object.const_get(name)
      raise ArgumentError, name if on.is_a?(Module)
      got = begin
        Rails.application.executor.wrap { on.public_send(method, *JSON.parse(given)) }
      rescue StandardError, NotImplementedError, Timeout::Error => e
        return "e" + [ e.class.name.to_s, e.message.to_s.scrub, e.class.ancestors.filter_map(&:name).join("\n") ].join("\0")
      end
      return "knull" unless wanted == "1"
      plain?(got) ? "k" + JSON.generate(got) : "o"
    end
    def self.plain?(x, depth = 0)
      case x
      when nil, true, false, Integer, String then x.is_a?(String) ? x.valid_encoding? : true
      when Float then x.finite?
      when Array then depth < 32 && x.all? { plain?(_1, depth + 1) }
      when Hash then depth < 32 && x.all? { |k, v| k.is_a?(String) && plain?(v, depth + 1) }
      else false
      end
    end

    def self.rich(html)
      raise ArgumentError, "an attachment" if html.include?("action-text-attachment")
      ActionText::Content.load(html)
    end

    # A question is a count and as many texts, each a length and its bytes.
    def self.texts(question)
      at = 4
      Array.new(question.unpack1("L")) do
        size = question.unpack1("L", offset: at)
        at += 4 + size
        question.byteslice(at - size, size).force_encoding(Encoding::UTF_8)
      end
    end

    def self.reply(question)
      kind, *given = texts(question)
      return "pong".b if kind == "ping"
      return call(*given).b if kind == "call" && given.size == 4
      return with_headers(*given).b if kind == "with_headers" && given.size.odd?
      return Rails.application.executor.wrap { own(*given) }.b if kind == "own" && given.size == 5
      Rails.application.executor.wrap { KINDS.fetch(kind).call(*given) }.to_str.b
    rescue StandardError, NotImplementedError => e
      # Then the whole page is Rails'. The kind and the error, never the text.
      Rails.logger&.warn("bor: no value from #{kind}: #{e.class}")
      nil
    end

    def self.serve(line)
      while (n = line.read(4))
        answer = reply(line.read(n.unpack1("L")))
        line.write(answer ? [answer.bytesize].pack("L") + answer : "\xff\xff\xff\xff".b)
      end
    rescue SystemCallError, IOError
      nil
    ensure
      line.close
    end

    # One process answers, the first that has the app ready; when it ends, the next one that waits takes over.
    def self.start(path)
      Thread.new do
        Thread.current.name = "bor values"
        Thread.current.report_on_exception = false
        3000.times { break if defined?(Rails.application) && Rails.application&.initialized?; sleep 0.2 }
        next unless defined?(Rails.application) && Rails.application&.initialized?
        lock = File.open("#{path}.lock", File::RDWR | File::CREAT, 0o600)
        lock.flock(File::LOCK_EX)
        File.delete(path) if File.exist?(path)
        door = UNIXServer.new(path)
        File.chmod(0o600, path)
        loop { Thread.new(door.accept) { serve(_1) } }
      end
    end
  end
  require "socket"
  BorValues.start(ENV["BOR_VALUES"])
end
