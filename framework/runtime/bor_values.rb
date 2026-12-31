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
      # sanitize(html), with the app's own lists of tags and attributes or without
      "sanitize" => ->(html, tags = "", attributes = "") {
        o = {}
        o[:tags] = tags.split(" ") unless tags.empty?
        o[:attributes] = attributes.split(" ") unless attributes.empty?
        ActionController::Base.helpers.sanitize(html, o)
      }
    }.freeze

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
