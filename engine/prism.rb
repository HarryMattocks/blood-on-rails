# frozen_string_literal: true

require "yaml"

# Writes src/prism.blood from Prism's own description of its tree: a number for each kind of node, where each field
# sits in the tape that src/tree.blood unpacks, and how to unpack it.
config = YAML.load_file(File.join(__dir__, "vendor/prism/config.yml"))
snake = ->(s) { s.delete_suffix("Node").gsub(/([a-z])([A-Z])/, '\1_\2').upcase }

out = +<<~BLOOD
  /// Prism's tree: written by prism.rb from vendor/prism/config.yml, not by hand.
  namespace rb

BLOOD
shapes = [""]
config["nodes"].each.with_index(1) do |node, number|
  name = snake[node["name"]]
  out << "pub const P_#{name}: u32 = #{number}\n"
  at = 4
  shapes << (node["fields"] || []).map do |field|
    # The letter says how a field is packed; its size is how many words it takes on the tape.
    letter, size = {
      "node" => ["n", 1], "node?" => ["n", 1], "node[]" => ["l", 2], "string" => ["s", 2], "constant" => ["c", 1],
      "constant?" => ["c", 1], "location" => ["p", 2], "location?" => ["q", 2], "uint8" => ["b", 1], "uint32" => ["c", 1],
      "constant[]" => ["C", 2], "integer" => ["i", 2], "double" => ["d", 2]
    }.fetch(field["type"])
    out << "pub const #{name}_#{field["name"].upcase}: u64 = #{at}\n"
    at += size
    letter
  end.join
end
out << "\n"
flags = config["flags"].to_h { |set| [set["name"], set["values"].map { _1["name"] }] }
out << "/// Bits of a node's flags. Every kind has the first two.\npub const PF_NEWLINE: u32 = 1\npub const PF_STATIC_LITERAL: u32 = 2\n"
flags.each do |set, names|
  names.each.with_index(2) { |name, bit| out << "pub const PF_#{set.sub(/(Node)?Flags\z/, "").gsub(/([a-z])([A-Z])/, '\1_\2').upcase}_#{name}: u32 = #{1 << bit}\n" }
end
out << "\npub const SHAPES: [str; #{shapes.size}] = [\n"
shapes.each_slice(12) { |row| out << "    " << row.map(&:inspect).join(", ") << ",\n" }
out << "]\n"
errors = config["errors"].map { _1["name"] }
out << "\n/// The parser's complaints by number.\npub const FAULTS: [str; #{errors.size}] = [\n"
errors.each_slice(4) { |row| out << "    " << row.map(&:inspect).join(", ") << ",\n" }
out << "]\n"
File.write(File.join(__dir__, "src/prism.blood"), out)
