# Constant lookups: top-level, lexical, and qualified paths.
TOP_C = 7

module Outer
  MID_C = 11

  module Inner
    VAL_C = 13

    def self.run
      s = 0
      i = 0
      while i < 1_000_000
        s += TOP_C + MID_C + VAL_C + Outer::MID_C + Outer::Inner::VAL_C
        i += 1
      end
      s
    end
  end
end

puts Outer::Inner.run
