# frozen_string_literal: true
module Bor
  # {}.compare_by_identity: a hash whose keys are the very objects it was given (`@keys ||= {}.compare_by_identity;
  # @keys[message] ||= ...`). Its type says so: [:hash, K, V, :id]. A record or an object of the app's own is one place in
  # its pool for as long as it is that object, so the same object is the same place. Its keys are records or objects;
  # it is asked, written to, and asked its size, and whatever else is asked of it is Rails'.
  module IdentityHashes
    # The mark of a hash the source spells out that compare_by_identity was asked of: its own empty hash.
    IDENT_EMPTY = {}.freeze
    ID_ASKS = %i[[] []= key? has_key? include? member? fetch delete size length empty? compare_by_identity compare_by_identity?].freeze

    def ident?(t) = hash?(t) && t[3] == :id
    def join(a, b, at = nil)
      if hash?(a) && hash?(b) && (ident?(a) || ident?(b)) && a != b
        return [:hash, join(a[1], b[1], at), join(a[2], b[2], at), :id] if ident?(a) && ident?(b)
        # One of each: whichever it is where the program runs.
        return union(a, b) || nope("a hash by identity where another may be")
      end
      super
    end
    def lies_as?(a, b)
      return false if hash?(a) && hash?(b) && ident?(a) != ident?(b)
      super
    end
    def hash_new(kt, vt) = @ident_new ? hold(super.code, [:hash, kt, vt, :id]) : super
    def ident_spelled?(v) = v.is_a?(V) && v.type == :options && v.lit.equal?(IDENT_EMPTY)
    def real_type(v)
      t = super
      ident_spelled?(v) && hash?(t) ? [:hash, t[1], t[2], :id] : t
    end
    def to_hash(v, t = nil)
      return super unless ident_spelled?(v)
      @ident_new, was = true, @ident_new
      begin
        super(v, t && [:hash, t[1], t[2]])
      ensure
        @ident_new = was
      end
    end
    def coerce(v, t, node = nil)
      return to_hash(v, t) if ident_spelled?(v) && ident?(t)
      nope("a hash by identity kept where a hash by equality is") if ident_spelled?(v) && hash?(t)
      super
    end
    def hash_at(h, k)
      return super unless ident?(h.type)
      k = settle(k)
      return "(0i64 - 1)" if void?(h.type[1])
      kt = h.type[1]
      nope("#{show(k.type)} as a key of a hash by identity") unless kt.is_a?(Array) && %i[obj inst].include?(kt[0]) && k.type == kt
      k = held(k)
      i, r = tmp, tmp
      emit "let #{r}: i64 = 0 - 1"
      emit "for #{i} in 0..#{hkeys(h)}.len() { if #{hkeys(h)}[#{i}] == #{k.code} { #{r} = #{i}.to_i64()\nbreak } }"
      r
    end
    def typed_call(me, n, args, used)
      if n.name == :compare_by_identity && args.empty? && !n.block
        # Still the hash the source spells out, marked: it is made, by identity, as the type it is kept as says.
        return V.new(nil, :options, IDENT_EMPTY) if me.type == :options && me.lit.empty?
        return me if ident?(me.type)
        nope("compare_by_identity of #{show(me.type)}", n)
      end
      return from_ruby(ident?(me.type)) if n.name == :compare_by_identity? && args.empty? && hash?(me.type)
      nope("`#{n.name}` on a hash by identity", n) if ident?(me.type) && !ID_ASKS.include?(n.name)
      super
    end
  end
  class Compiler
    prepend IdentityHashes
  end
end
