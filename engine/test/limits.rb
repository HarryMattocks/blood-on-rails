# Packed-field limits, >4 MB code units, transient AST/ISeq/to_binary zero-leak, and wide param/ver/epoch cases.
require "tempfile"
require "coverage"

# 1. Single compiled unit larger than 4 MB (old 22-bit MORE_MASK ceiling), including to_binary / load_from_binary.
big_str = "A" * (4_500_000)
big_src = "s = #{big_str.inspect}; [s.bytesize, s[0], s[-1]]"
big_iseq = RubyVM::InstructionSequence.compile(big_src, "big_unit.rb")
big_bin = big_iseq.to_binary("extra-tag")
p [:big_eval, big_iseq.eval]
p [:big_extra, RubyVM::InstructionSequence.load_from_binary_extra_data(big_bin)]
p [:big_load, RubyVM::InstructionSequence.load_from_binary(big_bin).eval]

# 2. Transient RubyVM::AbstractSyntaxTree parsing & node_id_for_backtrace_location (must match CRuby, zero leak).
ast_src = (1..30).map { |i| "def f#{i}(a, b = #{i}); x = \"s#{i}\"; [a + b, :k#{i}, /r#{i}/, x]; end" }.join("\n")
last_type = nil
last_children = nil
30.times do
  node = RubyVM::AbstractSyntaxTree.parse(ast_src)
  last_type = node.type
  last_children = node.children.size
end
def __ast_boom; raise "hi"; end
loc = begin; __ast_boom; rescue => e; e.backtrace_locations.first; end
nid = RubyVM::AbstractSyntaxTree.node_id_for_backtrace_location(loc)
of_node = RubyVM::AbstractSyntaxTree.of(method(:__ast_boom))
p [:ast, last_type, last_children, Integer === nid && nid > 0, of_node.type, of_node.children.first]

# 3. Transient compile_file -> to_binary (Bootsnap outdated-cache pattern) & compile -> to_a / disasm / trace_points.
tmp = Tempfile.new(["bor_lim", ".rb"])
tmp.write("def __tmp_f(x); x * 3 + 1; end\n__tmp_f(7)\n")
tmp.flush
bins = []
40.times do
  is = RubyVM::InstructionSequence.compile_file(tmp.path)
  b = is.to_binary
  bins << b.bytesize
end
loaded_tmp = RubyVM::InstructionSequence.load_from_binary(
  RubyVM::InstructionSequence.compile_file(tmp.path).to_binary
)
c_is = RubyVM::InstructionSequence.compile("a = 1\nb = a + 2\nb", "t.rb", "t.rb", 10)
p [:compile_file_bin, bins.uniq.size, loaded_tmp.eval]
p [:compile_meta, c_is.path, c_is.label, c_is.first_lineno, c_is.to_a[0], c_is.disasm.include?("putobject"), c_is.trace_points.size > 0, c_is.eval]
tmp.close!

# 4. Wide parameter counts exceeding u8 (MethodFast.lead) and i8 (Prc.fast_lead).
m_params = (1..270).map { |i| "a#{i}" }.join(", ")
m_body = (1..270).map { |i| "a#{i}" }.join(" + ")
eval("def __wide_meth(#{m_params}); #{m_body}; end")
b_params = (1..140).map { |i| "b#{i}" }.join(", ")
b_body = (1..140).map { |i| "b#{i}" }.join(" + ")
wide_blk = eval("proc { |#{b_params}| #{b_body} }")
p [:wide_params, __wide_meth(*(1..270).to_a), wide_blk.call(*(1..140).to_a)]

# 5. Array mutation counter (Arr.ver u16 wraparound) past 65,536 mutations.
arr = []
70_000.times { |i| arr << i; arr.pop }
p [:arr_ver_ok, arr.size]

# 6. Line number int32 bounds check (RangeError).
line_errs = [2_147_483_648, -2_147_483_649].map do |ln|
  begin
    eval("1", binding, "x.rb", ln)
    :ok
  rescue RangeError
    :range
  end
end
p [:line_range, line_errs]

# 7. Epoch invalidation correctness across repeated method/const/ivar/global changes.
class EpochCheck
  C = 0
  def m; 0; end
end
ec = EpochCheck.new
ok_m = ok_c = ok_g = true
150.times do |i|
  EpochCheck.define_method(:m) { i }
  ok_m &&= (ec.m == i)
  EpochCheck.send(:remove_const, :C)
  EpochCheck.const_set(:C, i)
  ok_c &&= (EpochCheck::C == i)
  $__lim_g = i
  ok_g &&= ($__lim_g == i)
end
p [:epochs, ok_m, ok_c, ok_g]
