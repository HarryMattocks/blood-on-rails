# Codes of places: some have a second code, some have none.
class Places
  KNOWN = {
    "AAA" => [ "aa", "One" ], "BBB" => [ "bb", "Two" ], "CCC" => [ "cc", nil ], "DDD" => [ "dd", "Four" ], "EEE" => [ "ee", "Five" ],
    "FFF" => [ "ff", "Six" ], "GGG" => [ "gg", nil ], "HHH" => [ "hh", "Eight" ], "III" => [ "ii", "Nine" ], "JJJ" => [ "jj", "Ten" ],
    "KKK" => [ "kk", "Eleven" ], "LLL" => [ "ll", "Twelve" ], "MMM" => [ "mm", "Thirteen" ], "NNN" => [ "nn", "Fourteen" ]
  }.freeze
  PLAIN = %w[a b c d e f g h i j k l m n].to_h { [ _1, [ _1 * 2 ] ] }.freeze

  def self.of(code) = KNOWN[code] || PLAIN[code] || [ nil, code ]
  def self.all(more) = (more ? PLAIN.merge("z" => [ nil ]) : PLAIN).map { |k, v| "#{k}#{v.first}" }.join
end
