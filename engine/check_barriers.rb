# frozen_string_literal: true

# Static check that every heap container mutation in src/*.blood goes through
# the barriered store helpers in src/heap.blood, except for a short allowlist
# of fresh-allocation initializers and GC sweep clearers.
#
# Usage: ruby check_barriers.rb

root = File.expand_path("src", __dir__)

RAW_STORES = [
  ["arr",  /arrs\[[^\]]+\]\.v(\[[^\]]*\]\s*=(?!=)|\s*=(?!=)|\.(push|insert|swap|extend|append_copy)\()/],
  ["arr",  /mut\s+vm\.arrs\[[^\]]+\]\.v\b/],
  ["hsh",  /hshs\[[^\]]+\]\.(vals\[[^\]]*\]\s*=(?!=)|keys\[[^\]]*\]\s*=(?!=)|vals\s*=(?!=)|keys\s*=(?!=)|(vals|keys)\.push\(|add\(|(preset|maker)\s*=(?!=))/],
  ["obj",  /objs\[[^\]]+\]\.iv(\[[^\]]*\]\s*=(?!=)|\s*=(?!=)|\.(push|insert)\()/],
  ["obj",  /mut\s+vm\.objs\[[^\]]+\]\.iv\b/],
  ["env",  /envs\[[^\]]+\]\.(v(\[[^\]]*\]\s*=(?!=)|\s*=(?!=)|\.push\()|(up|blk|me|last|line)\s*=(?!=))/],
  ["prc",  /prcs\[[^\]]+\]\.(env|me|val)\s*=(?!=)/],
  ["rng",  /rngs\[[^\]]+\]\.(a|b)\s*=(?!=)/],
  ["mat",  /mats\[[^\]]+\]\.(str|re)\s*=(?!=)/],
  ["reg",  /regs\[[^\]]+\]\.src\s*=(?!=)/],
  ["mth",  /mths\[[^\]]+\]\.me\s*=(?!=)/],
].freeze

# Functions explicitly allowed to touch raw container fields directly:
# - fresh free-list slot initializers (before `born_ref`, with no calls in between),
# - GC sweep/recycle clearers (clearing dead slots into free lists),
# - C-API raw array pointer exposure (`c_ary_ptr` marks array shady; `c_apply` reads only),
# - `std.mem.take` moving out of a brand-new temporary array in `arr_uniq_now`.
ALLOWED = {
  "src/heap.blood"  => %w[Vm.arr_from_st Vm.arr_pair_st Vm.arr_dup_warm Vm.arr_plus_warm Vm.arr_part_warm Vm.arr_capi_warm Vm.arr_hash_side_warm Vm.obj_dup_warm Vm.hsh_dup_warm Vm.sweep_dead_young Vm.collect_major],
  "src/run.blood"   => %w[Vm.env_new Vm.env_done],
  "src/vm.blood"    => %w[Vm.hash_new Vm.obj_new_st Vm.obj_new_iv1],
  "src/fast.blood"  => %w[Vm.dup_fast],
  "src/capi.blood"  => %w[c_ary_ptr c_call_super],
  "src/array.blood" => %w[arr_uniq_now],
}.freeze

FN_DEF = /^(?:@\w+(?:\([^)]*\))?\s+)*(?:pub\s+)?fn\s+([A-Za-z0-9_.]+)/

violations = []

Dir.glob(File.join(root, "*.blood")).sort.each do |path|
  rel = "src/#{File.basename(path)}"
  allowed_fns = ALLOWED.fetch(rel, [])
  in_helpers = false
  cur_fn = "<top>"

  File.readlines(path).each_with_index do |line, i|
    lineno = i + 1
    s = line.strip
    if s.include?("structural barriered stores")
      in_helpers = !s.start_with?("// --- end")
      next
    end
    next if in_helpers || s.start_with?("//")

    if (m = FN_DEF.match(s))
      cur_fn = m[1]
    end

    RAW_STORES.each do |tag, rx|
      next unless rx.match?(line)
      next if allowed_fns.include?(cur_fn)
      violations << "#{rel}:#{lineno} (#{cur_fn}) [#{tag}] #{s}"
      break
    end
  end
end

if violations.empty?
  puts "check_barriers: ok (0 unguarded raw stores)"
  exit 0
else
  warn "check_barriers: FAILED — #{violations.size} unguarded raw container store(s):"
  violations.each { |v| warn "  #{v}" }
  exit 1
end
