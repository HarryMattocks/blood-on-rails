# Turns real Rails helper output into templates.
#
# A helper is called at compile time with marker values. Where a marker shows up in the output
# becomes a hole for the runtime value, and further calls check that the template really predicts
# the output (short, long, empty and hostile strings). A helper that fails the check is not compiled.
module Bor
  class Unsupported < StandardError
    attr_reader :node
    def initialize(message, node = nil) = (super(message); @node = node)
  end

  Hole = Struct.new(:arg, :enc)

  module Probe
    ENCODERS = {
      raw: ->(s) { s },
      html: ->(s) { ERB::Util.html_escape(s).to_str },
      url: ->(s) { ERB::Util.url_encode(s) },
      url_html: ->(s) { ERB::Util.html_escape(ERB::Util.url_encode(s)).to_str }
    }
    HOSTILE = "q<&\"' /%z"
    CHECKS = ["w", "The quick brown fox jumps over the lazy dog, twice over " * 3, HOSTILE, "42"]

    # Yields an array of n strings and expects the helper's output. Returns [String | Hole, ...].
    def self.template(n, extra: [], ints: [])
      marks = Array.new(n) { |i| ints[i] ? 918_273_000 + i : "bor#{i}x#{(i * 7919 + 104729).to_s(36)}x" }
      base = yield(marks).to_str
      parts = [base]
      marks.each_with_index do |mark, i|
        parts = parts.flat_map do |part|
          next [part] unless part.is_a?(String)
          pieces = part.split(mark.to_s, -1)
          pieces.flat_map.with_index { |x, k| k.zero? ? [x] : [Hole.new(i, nil), x] }
        end
      end
      parts.reject! { |x| x == "" }
      infer_encodings(parts, marks, ints) { |vals| yield(vals).to_str }
      checks = CHECKS + extra
      n.times do |i|
        (ints[i] ? [1, 7, 1234567890] : checks).each do |value|
          vals = marks.dup.tap { |a| a[i] = value }
          raise Unsupported, "helper output depends on the value in a way probing cannot capture" unless fill(parts, vals) == yield(vals).to_str
        end
      end
      parts
    end

    def self.infer_encodings(parts, marks, ints)
      holes = parts.grep(Hole)
      holes.each { |h| h.enc = :raw if ints[h.arg] }
      open = holes.reject(&:enc)
      return if open.empty?
      marks.each_index do |i|
        mine = open.select { |h| h.arg == i }
        next if mine.empty?
        want = yield(marks.dup.tap { |a| a[i] = HOSTILE })
        found = ENCODERS.keys.repeated_permutation(mine.size).find do |encs|
          mine.zip(encs) { |h, e| h.enc = e }
          vals = marks.dup.tap { |a| a[i] = HOSTILE }
          parts.all? { |x| x.is_a?(String) || x.enc || x.arg != i } && fill(parts.map { |x| x.is_a?(Hole) && x.enc.nil? ? Hole.new(x.arg, :raw) : x }, vals) == want
        end if mine.size <= 4
        raise Unsupported, "helper escapes a value in an unknown way" unless found
      end
    end

    def self.fill(parts, vals) = parts.map { |x| x.is_a?(String) ? x : ENCODERS.fetch(x.enc || :raw).(vals[x.arg].to_s) }.join
  end
end
