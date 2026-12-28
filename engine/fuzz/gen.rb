# frozen_string_literal: true

# Adversarial Ruby program generator for differential testing of the instruction loop.
# Every generated program is valid Ruby, always terminates, and prints deterministic results.
# Mode :batch avoids mutating core classes globally; mode :solo also emits core-class redefs,
# callcc, and deep recursion up to SystemStackError.
class FuzzGen
  def initialize(seed)
    @rng = Random.new(seed)
    @seq = 0
  end

  def pick(arr) = arr[@rng.rand(arr.size)]
  def rand_int(lo, hi) = lo + @rng.rand(hi - lo + 1)
  def coin(prob = 0.5) = @rng.rand < prob
  def fresh(prefix = "v") = "#{prefix}#{@seq += 1}"

  def lit
    case @rng.rand(12)
    when 0..3 then rand_int(-50, 50).to_s
    when 4 then pick(%w[0 1 -1 2 3 7 100 1000000000000000000000])
    when 5 then pick(%w[nil true false])
    when 6 then pick(%w[:a :b :c :k :x])
    when 7 then pick(['""', '"ab"', '"hello"', '"x_1"'])
    when 8 then "[#{rand_int(0, 5)}, #{rand_int(0, 5)}]"
    when 9 then "{a: #{rand_int(1, 9)}, b: #{rand_int(1, 9)}}"
    when 10 then pick(%w[1.5 -2.25 0.0])
    else "(#{rand_int(1, 3)}..#{rand_int(4, 6)})"
    end
  end

  def expr(vars, depth = 0)
    return pick(vars) if depth > 2 && !vars.empty? && coin(0.6)
    return lit if depth > 2

    case @rng.rand(14)
    when 0..2 then vars.empty? ? lit : pick(vars)
    when 3..4 then lit
    when 5
      op = pick(%w[+ - *])
      "(#{rand_int(-10, 10)} #{op} #{rand_int(-10, 10)})"
    when 6
      op = pick(%w[== != < <= > >=])
      "(#{rand_int(-5, 5)} #{op} #{rand_int(-5, 5)})"
    when 7
      "(#{expr(vars, depth + 1)} ? #{expr(vars, depth + 1)} : #{expr(vars, depth + 1)})"
    when 8
      "[#{expr(vars, depth + 1)}, #{expr(vars, depth + 1)}]"
    when 9
      "{a: #{expr(vars, depth + 1)}, b: #{rand_int(0, 9)}}"
    when 10
      "\"v:\#{#{expr(vars, depth + 1)}}\""
    when 11
      "(#{vars.empty? ? lit : pick(vars)}&.to_s)"
    when 12
      "([10, 20, 30][#{rand_int(0, 3)}] || #{rand_int(1, 9)})"
    else
      "(!#{expr(vars, depth + 1)})"
    end
  end

  def gc_line
    coin(0.25) ? "GC.start" : nil
  end

  # Generate one self-contained program for the given category (or random category).
  def generate(mode: :batch, kind: nil)
    batch_kinds = %i[
      random_program
      random_program
      random_program
      random_program
      chaos_vm
      chaos_vm
      chaos_vm
      chaos_vm
      chaos_vm
      chaos_vm
      chaos_vm
      chaos_vm
      params_and_calls
      blocks_and_jumps
      rescue_ensure_retry
      while_until_break
      case_and_pattern
      masgn_and_opassign
      vars_and_consts
      dynamic_dispatch_super
      refine_and_singleton
      binding_and_eval
      fibers_and_enums
      threads_handover
      collections_and_strings
      cache_warm_and_break
      deep_blocks_closures
      polymorphic_loop
      fixnum_overflow
      ivar_freeze_remove
      core_subclasses
      fused_branches_weird
      tracepoint_midrun
      super_variants
      large_case_jump
      deep_recursion_unwind
      params_forwarding
      heap_env_ops
      hash_custom_keys
    ]
    solo_kinds = %i[
      core_redef_midrun
      core_redef_midrun
      core_redef_midrun
      stack_overflow_recover
      stack_overflow_recover
      callcc_basic
      random_program
    ]
    k = kind || pick(mode == :solo ? solo_kinds : batch_kinds)
    code = send(:"gen_#{k}")
    [k, code]
  end

  # 0. Truly random compositional Ruby program: random method signatures, random nested control flow,
  #    closures, heap-env migration, exceptions, caches, and polymorphic calls. Always terminates.
  def gen_random_program
    out = []
    out << "log = []"
    n_methods = rand_int(2, 4)
    sigs = []
    # Optional base + subclass with super & prepend
    use_class = coin(0.6)
    cname = fresh("K")
    bname = fresh("B")
    if use_class
      out << "class #{bname}"
      out << "  def initialize(x = 1); @a = x; @b = x + 2; end"
      out << "  def step(x, k: 1); @a += x.to_i + k; block_given? ? yield(@a) : @a; end"
      out << "  def tag; :base; end"
      out << "end"
      out << "class #{cname} < #{bname}"
      if coin(0.4)
        out << "  prepend(Module.new { def tag; [:p, super]; end })"
      end
      out << "  def step(x, k: 1, &blk); r = super(x.to_i + 1, k: k, &blk); @b += 1; [r, @b]; end"
      out << "  def tag; [:sub, super]; end"
      out << "end"
    end

    # Generate random methods with varied parameter shapes
    n_methods.times do |mi|
      mname = "fn_#{mi}"
      shape = pick(%i[plain opt rest kw full fwd])
      sigs << [mname, shape]
      params = case shape
               when :plain then "a, b"
               when :opt then "a, b = #{rand_int(1, 5)}, c = a.to_i + 1"
               when :rest then "a, *r, z"
               when :kw then "a, k1: #{rand_int(1, 7)}, k2: #{rand_int(2, 9)}, **kw"
               when :full then "a, b = 2, *r, k: 3, &blk"
               when :fwd then "a, b = 1, &blk"
               end
      out << "def #{mname}(#{params})"
      vars = case shape
             when :plain then %w[a b]
             when :opt then %w[a b c]
             when :rest then %w[a z]
             when :kw then %w[a k1 k2]
             when :full then %w[a b k]
             when :fwd then %w[a b]
             end
      out << "  acc = #{rand_int(0, 10)}"
      vars << "acc"
      # Emit 2-4 random statements in method body
      rand_int(2, 4).times do
        out << gen_stmt(vars, in_loop: false, in_block: false, in_method: true, depth: 0, has_blk: (shape == :full || shape == :fwd), prev_sigs: sigs[0...mi])
      end
      out << "  acc"
      out << "end"
    end

    # Driver loop: warm caches across 3-5 iterations, optionally mutate a singleton or run GC
    out << "obj = #{cname}.new(#{rand_int(1, 5)})" if use_class
    out << "top_x = #{rand_int(1, 9)}"
    out << "top_arr = [#{rand_int(1, 5)}, #{rand_int(2, 6)}, #{rand_int(3, 7)}]"
    out << "top_h = {a: #{rand_int(1, 9)}, b: #{rand_int(1, 9)}}"
    rounds = rand_int(3, 5)
    out << "#{rounds}.times do |round|"
    out << "  begin"
    sigs.each do |mname, shape|
      call = gen_call(mname, shape, "round + top_x")
      out << "    log << #{call}"
    end
    if use_class
      out << "    log << obj.step(round, k: round + 1) { |v| v + top_x }"
      out << "    log << obj.tag"
      if coin(0.45)
        out << "    if round == 2; def obj.tag; :singleton; end; end"
      end
    end
    if coin(0.35)
      out << "    log << top_arr.map { |e| e + round }"
    end
    if coin(0.35)
      out << "    top_h[:r] = round; log << top_h.values.sum"
    end
    out << "    GC.start if round == 2" if coin(0.3)
    out << "  rescue StandardError => e"
    out << "    log << [e.class.name, e.message]"
    out << "  end"
    out << "end"
    out << "p log"
    out.join("\n")
  end

  def gen_call(mname, shape, arg)
    case shape
    when :plain
      coin(0.3) ? "#{mname}(*[#{arg}, #{rand_int(1, 5)}])" : "#{mname}(#{arg}, #{rand_int(1, 5)})"
    when :opt
      case @rng.rand(3)
      when 0 then "#{mname}(#{arg})"
      when 1 then "#{mname}(#{arg}, #{rand_int(1, 5)})"
      else "#{mname}(#{arg}, #{rand_int(1, 5)}, #{rand_int(1, 5)})"
      end
    when :rest
      coin(0.4) ? "#{mname}(#{arg}, *[1, 2], #{rand_int(1, 5)})" : "#{mname}(#{arg}, #{rand_int(1, 4)}, #{rand_int(1, 4)})"
    when :kw
      case @rng.rand(3)
      when 0 then "#{mname}(#{arg})"
      when 1 then "#{mname}(#{arg}, k1: #{rand_int(1, 5)}, extra: 9)"
      else "#{mname}(#{arg}, **{k2: #{rand_int(1, 5)}, z: 3})"
      end
    when :full
      if coin(0.5)
        "#{mname}(#{arg}, 1, 2, k: #{rand_int(1, 5)}) { |u| u.to_i + 3 }"
      else
        "#{mname}(#{arg}, k: #{rand_int(1, 5)}, &proc { |u| u.to_i * 2 })"
      end
    when :fwd
      "#{mname}(#{arg}, #{rand_int(1, 4)}) { |u| u.to_i + 1 }"
    end
  end

  def gen_stmt(vars, in_loop:, in_block:, in_method:, depth:, has_blk:, prev_sigs:)
    pad = "  " * (depth + 1)
    if depth >= 2
      return "#{pad}acc = acc.to_i + #{rand_int(1, 9)}"
    end

    case @rng.rand(17)
    when 0 # while loop with break/next
      iv = fresh("i")
      lim = rand_int(2, 5)
      b = []
      b << "#{pad}#{iv} = 0"
      b << "#{pad}w = while #{iv} < #{lim}"
      b << "#{pad}  #{iv} += 1"
      b << "#{pad}  next if #{iv} == 2" if coin(0.4)
      b << "#{pad}  acc = acc.to_i + #{iv}"
      b << "#{pad}  break acc * 2 if #{iv} == #{lim - 1}" if coin(0.5)
      b << "#{pad}end"
      b << "#{pad}acc = acc.to_i + w.to_i"
      b.join("\n")
    when 1 # block iteration reading/writing outer local (forces heap Env!)
      bv = fresh("e")
      b = []
      b << "#{pad}r = [1, 2, 3].#{pick(%w[each map select]) } do |#{bv}|"
      b << "#{pad}  acc = acc.to_i + #{bv}"
      b << "#{pad}  next #{bv} * 3 if #{bv} == 2" if coin(0.35)
      b << "#{pad}  break acc + 7 if #{bv} == 3" if coin(0.35)
      b << "#{pad}  return acc + 11 if #{bv} == 2 && #{coin(0.25)}" if in_method && !in_block
      b << "#{pad}  #{bv} + acc.to_i"
      b << "#{pad}end"
      b << "#{pad}acc = acc.to_i + (r.is_a?(Array) ? r.size : r.to_i)"
      b.join("\n")
    when 2 # rescue/ensure/retry
      tv = fresh("tr")
      b = []
      b << "#{pad}#{tv} = 0"
      b << "#{pad}begin"
      b << "#{pad}  #{tv} += 1"
      b << "#{pad}  acc = acc.to_i + #{tv}"
      b << "#{pad}  raise RuntimeError, 'err' if #{tv} < 2" if coin(0.7)
      b << "#{pad}rescue RuntimeError"
      b << "#{pad}  acc = acc.to_i + 5"
      b << "#{pad}  retry if #{tv} < 2" if coin(0.6)
      b << "#{pad}ensure"
      b << "#{pad}  acc = acc.to_i + 1"
      b << "#{pad}end"
      b.join("\n")
    when 3 # binding + eval modifying local in running frame!
      b = []
      b << "#{pad}bnd = binding"
      b << "#{pad}eval('acc = acc.to_i + #{rand_int(2, 9)}', bnd)"
      b << "#{pad}acc = acc.to_i + bnd.local_variable_get(:acc).to_i"
      b.join("\n")
    when 4 # closure (proc/lambda) escaping to local & called twice
      lv = fresh("fn")
      is_lam = coin(0.5)
      b = []
      if is_lam
        b << "#{pad}#{lv} = ->(u, v = 2) { acc = acc.to_i + u + v; return acc * 2 if u > 2; acc }"
      else
        b << "#{pad}#{lv} = proc { |u, v = 2| acc = acc.to_i + u.to_i + v.to_i; acc }"
      end
      b << "#{pad}acc = #{lv}.call(1) + #{lv}.call(3, 4)"
      b.join("\n")
    when 5 # catch/throw across block
      tag = ":#{fresh('tg')}"
      b = []
      b << "#{pad}t = catch(#{tag}) do"
      b << "#{pad}  3.times { |k| acc = acc.to_i + k; throw(#{tag}, acc + 50) if k == 2 }"
      b << "#{pad}  acc"
      b << "#{pad}end"
      b << "#{pad}acc = t.to_i"
      b.join("\n")
    when 6 # case/when or case/in pattern matching
      if coin(0.5)
        b = []
        b << "#{pad}acc = acc.to_i + case acc.to_i % 4"
        b << "#{pad}when 0 then 10"
        b << "#{pad}when 1, 2 then 20"
        b << "#{pad}else 30"
        b << "#{pad}end"
        b.join("\n")
      else
        b = []
        b << "#{pad}case [acc.to_i, #{rand_int(1, 5)}]"
        b << "#{pad}in [p1, p2] if p1 >= 0"
        b << "#{pad}  acc = p1 + p2"
        b << "#{pad}else"
        b << "#{pad}  acc = acc.to_i + 1"
        b << "#{pad}end"
        b.join("\n")
      end
    when 7 # multiple assignment & splats & op-assign
      b = []
      b << "#{pad}m1, *m2, m3 = [acc.to_i, 1, 2, #{rand_int(3, 9)}]"
      b << "#{pad}m1 ||= 0; m1 += m2.size + m3"
      b << "#{pad}acc = m1"
      b.join("\n")
    when 8 # yield / block call if method takes block
      if has_blk
        "#{pad}acc = acc.to_i + (block_given? ? yield(acc).to_i : 1)"
      else
        "#{pad}acc = acc.to_i + [1, 2].sum { _1 + 1 }"
      end
    when 9 # call an earlier generated method (multi-frame!)
      if !prev_sigs.empty?
        pm, ps = pick(prev_sigs)
        "#{pad}acc = acc.to_i + #{gen_call(pm, ps, 'acc.to_i')}.to_i"
      else
        "#{pad}acc = acc.to_i + #{rand_int(1, 7)}"
      end
    when 10 # Fiber inside method
      fv = fresh("fb")
      b = []
      b << "#{pad}#{fv} = Fiber.new { |u| v = Fiber.yield(u + 1); v + acc.to_i }"
      b << "#{pad}acc = #{fv}.resume(acc.to_i) + #{fv}.resume(5)"
      b.join("\n")
    when 11 # Hash & Array op-assign + safe navigation
      hv = fresh("h")
      b = []
      b << "#{pad}#{hv} = {x: acc.to_i}; #{hv}[:x] += 3; #{hv}[:y] ||= 4"
      b << "#{pad}acc = (#{hv}[:x]&.+(#{hv}[:y])).to_i"
      b.join("\n")
    when 12 # String interpolation & mutation
      sv = fresh("s")
      b = []
      b << "#{pad}#{sv} = +\"a:\#{acc}\"; #{sv} << \"-\#{#{rand_int(1, 9)}}\""
      b << "#{pad}acc = acc.to_i + #{sv}.bytesize"
      b.join("\n")
    when 13 # Enumerator next
      ev = fresh("en")
      b = []
      b << "#{pad}#{ev} = [10, 20, 30].each"
      b << "#{pad}acc = acc.to_i + #{ev}.next + #{ev}.next"
      b.join("\n")
    when 14 # Nested if/else with sub-statement
      b = []
      b << "#{pad}if acc.to_i.even?"
      b << gen_stmt(vars, in_loop: in_loop, in_block: in_block, in_method: in_method, depth: depth + 1, has_blk: has_blk, prev_sigs: prev_sigs)
      b << "#{pad}else"
      b << gen_stmt(vars, in_loop: in_loop, in_block: in_block, in_method: in_method, depth: depth + 1, has_blk: has_blk, prev_sigs: prev_sigs)
      b << "#{pad}end"
      b.join("\n")
    when 15 # define_singleton_method / send
      ov = fresh("o")
      b = []
      b << "#{pad}#{ov} = Object.new; #{ov}.define_singleton_method(:go) { |u| u + acc.to_i }"
      b << "#{pad}acc = #{ov}.public_send(:go, #{rand_int(1, 5)})"
      b.join("\n")
    else # GC.start + numbered params
      b = []
      b << "#{pad}GC.start" if coin(0.35)
      b << "#{pad}acc = acc.to_i + [1, 2, 3].map { _1 * 2 }.sum"
      b.join("\n")
    end
  end

  # 1. Every parameter kind called with every argument kind
  def gen_params_and_calls
    out = []
    out << "res = []"
    out << "def m_all(a, b = #{rand_int(1, 9)}, *r, c, k1:, k2: #{rand_int(10, 19)}, **kw, &blk)"
    out << "  x = blk ? blk.call(a, b) : -1"
    out << "  [a, b, r, c, k1, k2, kw.sort, x]"
    out << "end"
    out << "def m_nokw(a, b = 2, **nil) = [a, b]"
    out << "def m_fwd(...) = m_all(...)"
    out << "def m_opt(a = 1, b = a + 2, c = b * 3) = [a, b, c]"
    out << "pr = proc { |u, v| u.to_i + v.to_i }"
    out << "lm = ->(u, v) { u.to_i * 10 + v.to_i }"
    out << "calls = ["
    out << "  -> { m_all(1, 2, k1: 3) },"
    out << "  -> { m_all(1, 2, 3, 4, 5, k1: 6, k2: 7, z: 8) },"
    out << "  -> { m_all(*[1, 2, 3], 4, **{k1: 9, extra: 10}, &pr) },"
    out << "  -> { m_all(1, 2, k1: 3, &lm) },"
    out << "  -> { m_all(1, 2, k1: 3) { |x, y| x - y } },"
    out << "  -> { m_fwd(1, 2, 3, k1: 4, extra: 5) { |x, y| x + y } },"
    out << "  -> { m_nokw(10) },"
    out << "  -> { m_nokw(10, 20, **{}) },"
    out << "  -> { m_nokw(10, k: 1) },"
    out << "  -> { m_all(1) },"
    out << "  -> { m_opt },"
    out << "  -> { m_opt(5) },"
    out << "  -> { m_opt(5, 6) },"
    out << "  -> { [1, 2, 3].map(&:to_s) },"
    out << "  -> { [1, 2, 3].map { _1 * #{rand_int(2, 5)} } },"
    out << "  -> { [[1, 2], [3, 4]].map { _1 + _2 } },"
    out << "]"
    out << "calls.each do |fn|"
    out << "  #{rand_int(2, 4)}.times do"
    out << "    begin; res << fn.call; rescue ArgumentError, TypeError => e; res << [e.class, e.message]; end"
    out << "  end"
    out << "end"
    out << gc_line if gc_line
    out << "p res"
    out.join("\n")
  end

  # 2. Blocks, procs, lambdas, yield, &blk, break/next/redo/return, throw/catch
  def gen_blocks_and_jumps
    out = []
    out << "res = []"
    out << "def run_yield(n)"
    out << "  acc = []"
    out << "  i = 0"
    out << "  while i < n"
    out << "    acc << yield(i)"
    out << "    i += 1"
    out << "  end"
    out << "  acc"
    out << "end"
    out << "def fwd_blk(n, &b) = run_yield(n, &b)"
    out << "def test_ret(mode)"
    out << "  x = 10"
    out << "  r = fwd_blk(4) do |i|"
    out << "    x += i"
    out << "    next i * 100 if mode == :next && i == 1"
    out << "    break [:broke, x, i] if mode == :break && i == 2"
    out << "    return [:ret, x, i] if mode == :return && i == 2"
    out << "    throw(:esc, [:threw, x, i]) if mode == :throw && i == 1"
    out << "    if mode == :redo && i == 1 && x < 20"
    out << "      x += 5"
    out << "      redo"
    out << "    end"
    out << "    x"
    out << "  end"
    out << "  [:done, r, x]"
    out << "end"
    out << "[:plain, :next, :break, :return, :redo].each do |m|"
    out << "  res << test_ret(m)"
    out << "end"
    out << "res << catch(:esc) { test_ret(:throw) }"
    out << "# Lambda return vs Proc return"
    out << "def lam_vs_proc"
    out << "  l = ->(v) { return v + 1 if v > 0; v - 1 }"
    out << "  a = [l.call(3), l.call(-2)]"
    out << "  pr = proc { |v| return [:from_proc, v, a] if v == 2; v * 2 }"
    out << "  a << pr.call(1)"
    out << "  a << pr.call(2)"
    out << "  [:never, a]"
    out << "end"
    out << "res << lam_vs_proc"
    out << "# Nested block break/return with ensure"
    out << "def nested_break"
    out << "  log = []"
    out << "  v = [1, 2, 3].each do |a|"
    out << "    begin"
    out << "      [10, 20].each do |b|"
    out << "        log << [a, b]"
    out << "        break if b == 10 && a == 2"
    out << "      end"
    out << "    ensure"
    out << "      log << [:ens, a]"
    out << "    end"
    out << "    break [:outer_broke, a] if a == 2"
    out << "  end"
    out << "  [v, log]"
    out << "end"
    out << "res << nested_break"
    out << gc_line if gc_line
    out << "p res"
    out.join("\n")
  end

  # 3. rescue/ensure/retry nesting with raises at random points
  def gen_rescue_ensure_retry
    lim = rand_int(2, 4)
    out = []
    out << "log = []"
    out << "def deep_err(n, log)"
    out << "  tries = 0"
    out << "  begin"
    out << "    tries += 1"
    out << "    log << [:try, n, tries]"
    out << "    if n > 0"
    out << "      deep_err(n - 1, log)"
    out << "    else"
    out << "      raise(tries < #{lim} ? ArgumentError : RuntimeError, \"boom:\#{tries}\")"
    out << "    end"
    out << "  rescue ArgumentError => e"
    out << "    log << [:resc_arg, n, e.message]"
    out << "    retry if tries < #{lim}"
    out << "    :arg_done"
    out << "  rescue RuntimeError => e"
    out << "    log << [:resc_rt, n, e.message]"
    out << "    #{coin ? 'raise KeyError, "wrapped"' : ':rt_done'}"
    out << "  ensure"
    out << "    log << [:ens, n, tries]"
    out << "  end"
    out << "end"
    out << "r = begin; deep_err(#{rand_int(1, 3)}, log); rescue KeyError => e; [:caught, e.message]; end"
    out << "# Ensure with return override"
    out << "def ens_ret(flag)"
    out << "  x = 1"
    out << "  begin"
    out << "    x = 2"
    out << "    raise 'x' if flag"
    out << "    return [:body, x]"
    out << "  rescue => e"
    out << "    x = 3"
    out << "    return [:resc, x, e.message]"
    out << "  ensure"
    out << "    x = 4"
    out << "    #{coin ? 'return [:ens_override, x] if flag' : 'nil'}"
    out << "  end"
    out << "end"
    out << "p [r, log, ens_ret(false), ens_ret(true)]"
    out.join("\n")
  end

  # 4. while/until with break values, next, redo
  def gen_while_until_break
    n1 = rand_int(4, 8)
    b1 = rand_int(2, n1 - 1)
    out = []
    out << "res = []"
    out << "i = 0; s = 0"
    out << "v1 = while i < #{n1}"
    out << "  i += 1"
    out << "  next if i == 2"
    out << "  s += i"
    out << "  break [:wb, i, s] if i == #{b1}"
    out << "end"
    out << "res << [v1, i, s]"
    out << "j = 0; t = 0; redid = false"
    out << "v2 = until j >= #{n1}"
    out << "  j += 1"
    out << "  if j == 3 && !redid; redid = true; t += 100; redo; end"
    out << "  t += j"
    out << "  break t * 10 if j == #{n1 - 1} && #{coin}"
    out << "end"
    out << "res << [v2, j, t]"
    out << "# Modifier while & begin..end while"
    out << "k = 0; arr = []"
    out << "arr << (k += 1) while k < 4"
    out << "res << arr"
    out << "p res"
    out.join("\n")
  end

  # 5. case/when (including large jump tables & custom ===) and pattern matching
  def gen_case_and_pattern
    out = []
    out << "res = []"
    out << "def big_case(x)"
    out << "  case x"
    (0..15).each { |i| out << "  when #{i} then :n#{i}" }
    out << "  when 'a', 'b' then :ab"
    out << "  when :sym then :s"
    out << "  else :other"
    out << "  end"
    out << "end"
    out << "[0, 5, 15, 16, 'a', 'c', :sym, nil].each { |v| res << big_case(v) }"
    out << "# Custom ==="
    out << "matcher = Object.new"
    out << "def matcher.===(o); o.is_a?(Integer) && o.even?; end"
    out << "[1, 2, 3, 4].each { |n| res << (case n; when matcher then :even; else :odd; end) }"
    out << "# Pattern matching (case/in, pin, guard, array, hash, regexp)"
    out << "pin = #{rand_int(1, 5)}"
    out << "samples = [[1, 2, 3], [pin, 9], {a: 1, b: [2, 3]}, 'foo42', {x: 10}]"
    out << "samples.each do |obj|"
    out << "  r = case obj"
    out << "      in [^pin, y] then [:pinned, y]"
    out << "      in [a, *mid, z] if a + z > 2 then [:arr, a, mid, z]"
    out << "      in {a: 1, b: [u, v]} => whole then [:hsh, u, v, whole[:a]]"
    out << "      in /foo(\\d+)/ then [:re, obj]"
    out << "      else [:no, obj.class.name]"
    out << "      end"
    out << "  res << r"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 6. Multiple assignment, nested destructuring, splats, op-assign, safe navigation
  def gen_masgn_and_opassign
    out = []
    out << "res = []"
    out << "a, b, c = 1, 2, 3"
    out << "a, b = b, a + c"
    out << "res << [a, b, c]"
    out << "x, *mid, y = [10, 20, 30, 40, 50]"
    out << "res << [x, mid, y]"
    out << "(p1, (p2, *p3)), p4 = [[1, [2, 3, 4]], 5]"
    out << "res << [p1, p2, p3, p4]"
    out << "h = {a: 1, b: nil}"
    out << "h[:a] += 5; h[:b] ||= 9; h[:c] ||= 7; h[:a] &&= h[:a] * 2"
    out << "arr = [10, 20, 30]; arr[1] += 3; arr[0] *= 2"
    out << "res << [h, arr]"
    out << "box = Struct.new(:v).new(nil)"
    out << "box.v ||= 4; box.v += 6; box.v &&= box.v + 1"
    out << "n = nil"
    out << "res << [box.v, n&.foo, box&.v&.+(1)]"
    out << "p res"
    out.join("\n")
  end

  # 7. Instance, class, global variables, constants and lookup
  def gen_vars_and_consts
    c1 = fresh("M")
    c2 = fresh("C")
    g = fresh("$fg_")
    out = []
    out << "res = []"
    out << "module #{c1}"
    out << "  VAL = #{rand_int(10, 99)}"
    out << "  @@cv = 1"
    out << "  def self.bump(d); @@cv += d; end"
    out << "  class #{c2}"
    out << "    INNER = VAL + 1"
    out << "    def initialize(x); @x = x; @y = x * 2; end"
    out << "    def read; [@x, @y, VAL, INNER, #{c1}.bump(2)]; end"
    out << "    def self.const_missing(name); :\"miss_\#{name}\"; end"
    out << "  end"
    out << "end"
    out << "#{g} = #{rand_int(1, 9)}"
    out << "o = #{c1}::#{c2}.new(#{rand_int(2, 8)})"
    out << "5.times { res << o.read }"
    out << "res << [#{c1}::#{c2}::NOPE, #{g}]"
    out << "'abc123def' =~ /([a-z]+)(\\d+)/"
    out << "res << [$1, $2, $&.to_s]"
    out << "p res"
    out.join("\n")
  end

  # 8. define_method, method_missing, super in all forms, prepend/include
  def gen_dynamic_dispatch_super
    out = []
    out << "res = []"
    out << "base = Class.new do"
    out << "  def f(a, b = 10, k: 1, &blk)"
    out << "    [:base, a, b, k, blk ? blk.call(a) : nil]"
    out << "  end"
    out << "  def z(a, b); [:base_z, a, b]; end"
    out << "end"
    out << "pre = Module.new do"
    out << "  def f(a, b = 10, k: 1, &blk); [:pre, super(a + 1, b, k: k + 1, &blk)]; end"
    out << "end"
    out << "inc = Module.new do"
    out << "  def z(a, b); [:inc, super]; end"
    out << "end"
    out << "sub = Class.new(base) do"
    out << "  prepend pre"
    out << "  include inc"
    out << "  def f(a, b = 10, k: 1, &blk)"
    out << "    r = [1].map { super(a, b, k: k) { |v| v * 2 } }"
    out << "    [:sub, r, super]"
    out << "  end"
    out << "  def z(a, b); a += 10; [:sub_z, super, super(a, b + 1)]; end"
    out << "  capture = #{rand_int(5, 15)}"
    out << "  define_method(:dyn) { |x, y: 2| capture += 1; [x, y, capture] }"
    out << "  def method_missing(m, *a, **kw, &b); [:mm, m, a, kw, b ? b.call : nil]; end"
    out << "  def respond_to_missing?(m, _ = false); m.to_s.start_with?('hi_'); end"
    out << "end"
    out << "o = sub.new"
    out << "4.times do |i|"
    out << "  res << o.f(i, k: i + 1) { |v| v + 100 }"
    out << "  res << o.z(i, i + 1)"
    out << "  res << o.dyn(i, y: i * 3)"
    out << "  res << o.hi_there(i, a: 1) { :blk }"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 9. prepend/refine/using, singleton classes, def obj.m
  def gen_refine_and_singleton
    rname = fresh("Ref")
    cname = fresh("Target")
    out = []
    out << "res = []"
    out << "class #{cname}"
    out << "  def val(x); x + 1; end"
    out << "end"
    out << "module #{rname}"
    out << "  refine #{cname} do"
    out << "    def val(x); super(x) * 10; end"
    out << "  end"
    out << "end"
    out << "o1 = #{cname}.new; o2 = #{cname}.new"
    out << "def o2.val(x); x + 1000; end"
    out << "5.times { |i| res << [o1.val(i), o2.val(i)] }"
    out << "u = Module.new do"
    out << "  using #{rname}"
    out << "  define_singleton_method(:run) { |a, b| [a.val(3), b.val(3)] }"
    out << "end"
    out << "3.times { res << u.run(o1, o2) }"
    out << "# Add singleton method AFTER cache warm-up"
    out << "def o1.val(x); x + 777; end"
    out << "3.times { |i| res << [o1.val(i), o2.val(i)] }"
    out << "p res"
    out.join("\n")
  end

  # 10. bindings and eval changing locals seen by running frames!
  def gen_binding_and_eval
    out = []
    out << "res = []"
    out << "def edit_local(n)"
    out << "  a = 10; b = 20; c = 30"
    out << "  bnd = binding"
    out << "  acc = []"
    out << "  n.times do |i|"
    out << "    acc << [a, b, c]"
    out << "    eval(\"a += \#{i + 1}; b = a * 2\", bnd)"
    out << "    acc << [a, b, c]"
    out << "    c += a"
    out << "  end"
    out << "  [acc, bnd.local_variable_get(:a), bnd.local_variable_set(:c, 999), c]"
    out << "end"
    out << "res << edit_local(4)"
    out << "# Block reading local changed by outer eval"
    out << "def block_and_eval"
    out << "  x = 1"
    out << "  rd = -> { x }"
    out << "  wr = ->(v) { x = v }"
    out << "  b = binding"
    out << "  a = [x, rd.call]"
    out << "  eval('x = 42', b)"
    out << "  a << [x, rd.call]"
    out << "  wr.call(77)"
    out << "  a << [x, eval('x', b)]"
    out << "  a"
    out << "end"
    out << "res << block_and_eval"
    out << gc_line if gc_line
    out << "p res"
    out.join("\n")
  end

  # 11. Fibers (yield/resume + transfer) and Enumerators (next/peek/rewind)
  def gen_fibers_and_enums
    out = []
    out << "require 'fiber'"
    out << "res = []"
    out << "f1 = Fiber.new do |start|"
    out << "  x = start"
    out << "  4.times do |i|"
    out << "    x = Fiber.yield([:f1, i, x])"
    out << "    x += i"
    out << "  end"
    out << "  [:f1_end, x]"
    out << "end"
    out << "v = 10"
    out << "5.times { v = f1.resume(v); res << v; v = v.is_a?(Array) ? v.last.to_i + 1 : 0 }"
    out << "# Enumerator next/peek/rewind"
    out << "e = Enumerator.new do |y|"
    out << "  3.times { |i| y << (i + 1) * 10 }"
    out << "end"
    out << "res << [e.peek, e.next, e.next]"
    out << "e.rewind"
    out << "acc = []"
    out << "loop { acc << e.next }"
    out << "res << acc"
    out << "# Fiber transfer ping-pong"
    out << "log = []"
    out << "main = Fiber.current"
    out << "fb = nil"
    out << "fa = Fiber.new do |v|"
    out << "  log << [:a1, v]"
    out << "  r = fb.transfer(v + 1)"
    out << "  log << [:a2, r]"
    out << "  main.transfer(r + 1)"
    out << "end"
    out << "fb = Fiber.new do |v|"
    out << "  log << [:b1, v]"
    out << "  fa.transfer(v + 10)"
    out << "end"
    out << "res << [fa.transfer(1), log]"
    out << "p res"
    out.join("\n")
  end

  # 12. Threads handing over in turn via Queue/Mutex
  def gen_threads_handover
    out = []
    out << "q1 = Thread::Queue.new; q2 = Thread::Queue.new"
    out << "log = []"
    out << "t = Thread.new do"
    out << "  5.times do |i|"
    out << "    v = q1.pop"
    out << "    s = (0..20).sum { |k| k + v }"
    out << "    log << [:child, i, s]"
    out << "    q2.push(s)"
    out << "  end"
    out << "end"
    out << "5.times do |i|"
    out << "  q1.push(i)"
    out << "  v = q2.pop"
    out << "  log << [:main, i, v]"
    out << "end"
    out << "t.join"
    out << "p log"
    out.join("\n")
  end

  # 13. String, Array, Hash building, mutation, freezing
  def gen_collections_and_strings
    out = []
    out << "res = []"
    out << "s = +''"
    out << "6.times { |i| s << \"x\#{i}-\" }"
    out << "res << [s, s.bytesize, s[1, 4], s.include?('x3')]"
    out << "a = [1, 2, 3]"
    out << "a.push(4, 5); a.unshift(0); a[2, 2] = [20, 21, 22]"
    out << "res << [a, a.pop, a.shift, a.select(&:even?), a.map { |v| v * 2 }]"
    out << "h = {}"
    out << "8.times { |i| h[\"k\#{i}\"] = i * i }"
    out << "h.delete('k3'); h2 = {**h, 'k0' => 99}"
    out << "res << [h.size, h['k4'], h2['k0'], h2.keys.sort]"
    out << gc_line if gc_line
    out << "p res"
    out.join("\n")
  end

  # 14. Warm caches in loops then break them mid-run (subclass/redef/prepend/undef)
  def gen_cache_warm_and_break
    out = []
    out << "res = []"
    out << "c = Class.new do"
    out << "  def calc(x); x + 1; end"
    out << "  def tag; :v1; end"
    out << "end"
    out << "o = c.new"
    out << "10.times do |i|"
    out << "  res << [o.calc(i), o.tag]"
    out << "  if i == 3"
    out << "    c.define_method(:calc) { |x| x * 10 }"
    out << "  elsif i == 6"
    out << "    m = Module.new { def tag; [:prep, super]; end }"
    out << "    c.prepend(m)"
    out << "  elsif i == 8"
    out << "    def o.calc(x); x - 100; end"
    out << "  end"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 15. Deeply nested closures with escaped heap Envs + GC
  def gen_deep_blocks_closures
    out = []
    out << "def make_chain(seed)"
    out << "  a = seed"
    out << "  f1 = ->(d) do"
    out << "    b = a + d"
    out << "    f2 = ->(e) do"
    out << "      c = b + e"
    out << "      a += 1; b += 2; c += 3"
    out << "      [a, b, c]"
    out << "    end"
    out << "    [f2.call(1), f2]"
    out << "  end"
    out << "  f1"
    out << "end"
    out << "chain = make_chain(#{rand_int(1, 20)})"
    out << "r1, inner1 = chain.call(5)"
    out << "GC.start"
    out << "r2, inner2 = chain.call(7)"
    out << "p [r1, inner1.call(2), r2, inner2.call(3), inner1.call(4)]"
    out.join("\n")
  end

  # 16. Polymorphic & megamorphic call sites (6+ classes in one loop)
  def gen_polymorphic_loop
    out = []
    out << "classes = #{rand_int(5, 9)}.times.map { |k| Class.new { define_method(:go) { |x| x * (k + 1) + k } } }"
    out << "objs = classes.map(&:new)"
    out << "res = []"
    out << "3.times do |round|"
    out << "  objs.each_with_index { |o, i| res << o.go(round + i) }"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 16b. Fixnum boundary overflow in OP_LOC_ADD_LIT_SET / OP_PLUS / OP_MINUS / OP_LT
  def gen_fixnum_overflow
    base = pick(["(1 << 61) - 3", "(1 << 62) - 3", "-(1 << 62) - 1", "(1 << 60) - 2"])
    step = pick([1, 2, 3, -1, -2])
    out = []
    out << "def bump(x)"
    out << "  r = []"
    out << "  6.times do |k|"
    out << "    x += #{step}"
    out << "    r << [x, x - 2, x + 3, x < (1 << 62), x <= (1 << 62), x > -(1 << 62), x >= -(1 << 62), x == (1 << 62)]"
    out << "    GC.start if k == 3" if coin(0.5)
    out << "  end"
    out << "  r"
    out << "end"
    out << "p [bump(#{base}), bump(#{base} + 1)]"
    out.join("\n")
  end

  # 16c. Warmed ivar/reader/writer caches + remove_instance_variable + freeze + polymorphic shapes
  def gen_ivar_freeze_remove
    out = []
    out << "class Box"
    out << "  attr_accessor :a, :b, :c"
    out << "  def initialize(a, b, mode)"
    out << "    if mode == 0; @a = a; @b = b; @c = a + b"
    out << "    else; @c = a + b; @b = b; @a = a; end"
    out << "  end"
    out << "  def read_a; @a; end"
    out << "  def write_a(v); @a = v; end"
    out << "  def or_a; @a || :fallback; end"
    out << "  def if_a; @a ? :yes : :no; end"
    out << "  def id_self; self; end"
    out << "  def id_arg(x); x; end"
    out << "end"
    out << "class SubBox < Box; end"
    out << "objs = [Box.new(1, 2, 0), Box.new(3, 4, 1), SubBox.new(5, 6, 0)]"
    out << "res = []"
    out << "4.times do |i|"
    out << "  objs.each do |o|"
    out << "    res << [o.a, o.read_a, o.or_a, o.if_a, o.id_self.equal?(o), o.id_arg(i)]"
    out << "  end"
    out << "  if i == 1"
    out << "    objs[0].remove_instance_variable(:@a)"
    out << "  elsif i == 2"
    out << "    objs[0].a = #{rand_int(10, 99)}"
    out << "    objs[1].write_a(#{rand_int(10, 99)})"
    out << "    objs[0].freeze"
    out << "    res << (begin; objs[0].a = 1; rescue FrozenError; :fw; end)"
    out << "    res << (begin; objs[0].write_a(1); rescue FrozenError; :fh9; end)"
    out << "  end"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 16d. Subclasses of String/Array/Hash + singleton overrides bypassing BOP fast paths
  def gen_core_subclasses
    out = []
    out << "class SubStr < String"
    out << "  attr_accessor :tag"
    out << "  def to_s; 'SUB:' + super; end"
    out << "  def empty?; super || length == 1; end"
    out << "  def <<(x); super(x); super('!'); end"
    out << "end"
    out << "class SubArr < Array"
    out << "  attr_accessor :tag"
    out << "  def [](i); v = super(i); v.is_a?(Integer) ? v + 100 : v; end"
    out << "  def size; super + 10; end"
    out << "  def empty?; false; end"
    out << "  def <<(v); super(v * 2); end"
    out << "end"
    out << "class SubHsh < Hash"
    out << "  def [](k); (super(k) || 0) + 5; end"
    out << "  def empty?; size == 1; end"
    out << "end"
    out << "def probe(a, h, s)"
    out << "  [a[0], a.size, a.empty?, (a << 3).size, h[:k], h.empty?, s.to_s, s.empty?, (s << 'z').dup]"
    out << "end"
    out << "a0 = [1, 2]; sa = SubArr.new([1, 2]); sa.tag = :t1"
    out << "h0 = {k: 7}; sh = SubHsh.new; sh[:k] = 7"
    out << "s0 = +'x'; ss = SubStr.new('x'); ss.tag = :t2"
    out << "res = [probe(a0, h0, s0), probe(sa, sh, ss), [sa.tag, ss.tag]]"
    out << "def a0.size; 777; end"
    out << "def s0.empty?; :sing; end"
    out << "res << [a0.size, s0.empty?, probe(a0, h0, s0)]"
    out << "p res"
    out.join("\n")
  end

  # 16e. Custom !, ==, nil?, empty? mixed with core values in fused branch ops
  def gen_fused_branches_weird
    out = []
    out << "class Weird"
    out << "  def initialize(v); @v = v; end"
    out << "  def !; @v == 0; end"
    out << "  def ==(o); @v == 7 || o == @v; end"
    out << "  def nil?; @v == 1; end"
    out << "  def empty?; @v == 2; end"
    out << "  def flag; @v.even?; end"
    out << "  def check"
    out << "    r = []"
    out << "    r << (flag ? :ft : :ff)"
    out << "    r << (!flag ? :nft : :nff)"
    out << "    r"
    out << "  end"
    out << "end"
    out << "def run_ops(x)"
    out << "  r = []"
    out << "  r << (!x ? :nt : :nf)"
    out << "  r << (x == 7 ? :et : :ef)"
    out << "  r << (x.nil? ? :nilt : :nilf)"
    out << "  r << (x.empty? ? :empt : :empf) if x.respond_to?(:empty?)"
    out << "  r << x.check if x.is_a?(Weird)"
    out << "  r"
    out << "end"
    out << "vals = [nil, false, true, 7, 8, :a, [], [1], '', 'a', {}, {a: 1}, Weird.new(0), Weird.new(1), Weird.new(2), Weird.new(7)]"
    out << "p [vals.map { |v| run_ops(v) }, vals.map { |v| run_ops(v) }]"
    out.join("\n")
  end

  # 16f. TracePoint enabled/disabled mid-loop around warmed lean calls + blocks + raise
  def gen_tracepoint_midrun
    out = []
    out << "def leaf(x); x * 2 + 1; end"
    out << "def mid(x)"
    out << "  r = leaf(x)"
    out << "  r += yield(r) if block_given?"
    out << "  raise 'tperr' if x == 3"
    out << "  r"
    out << "end"
    out << "ev = []"
    out << "tp = TracePoint.new(:call, :return, :raise) { |t| ev << [t.event, t.method_id] if t.method_id == :leaf || t.method_id == :mid }"
    out << "res = []"
    out << "5.times do |i|"
    out << "  work = -> { begin; mid(i) { |v| v + 1 }; rescue => e; e.message; end }"
    out << "  res << (i == 2 || i == 3 ? tp.enable(&work) : work.call)"
    out << "end"
    out << "p [res, ev]"
    out.join("\n")
  end

  # 16g. super in all forms: define_method, prepend, alias, singleton, initialize, forwarding blocks
  def gen_super_variants
    out = []
    out << "module Pre"
    out << "  def calc(x); [:pre, super(x + 1)]; end"
    out << "end"
    out << "class Base"
    out << "  def initialize(x = 1); @x = x; end"
    out << "  def calc(x); v = @x + x; block_given? ? yield(v) : v; end"
    out << "  def take_blk(x, &b); b ? b.call(@x + x) : @x + x; end"
    out << "end"
    out << "class Mid < Base"
    out << "  define_method(:calc) { |x| super(x * 2) }"
    out << "  def take_blk(x); super(x + 10); end"
    out << "end"
    out << "class Sub < Mid"
    out << "  prepend Pre"
    out << "  def initialize(x = 2); super(x + 5); end"
    out << "  alias orig_calc calc"
    out << "  def calc(x); [:sub, super(x + 3)]; end"
    out << "end"
    out << "s = Sub.new(#{rand_int(1, 9)})"
    out << "res = []"
    out << "4.times do |i|"
    out << "  res << s.calc(i)"
    out << "  res << s.calc(i) { |v| v * 10 }"
    out << "  res << s.take_blk(i) { |v| v + 100 }"
    out << "  def s.calc(x); [:sing, super(x)]; end if i == 1"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 16h. Large case/when jump tables (Symbol/Integer/String) + custom === + pattern matching
  def gen_large_case_jump
    out = []
    out << "def c_sym(x)"
    out << "  case x"
    out << "  when :s0 then 0; when :s1 then 1; when :s2 then 2; when :s3 then 3; when :s4 then 4"
    out << "  when :s5 then 5; when :s6 then 6; when :s7 then 7; when :s8 then 8; when :s9 then 9"
    out << "  else -1; end"
    out << "end"
    out << "def c_int(x)"
    out << "  case x"
    out << "  when 0 then :i0; when 1 then :i1; when 2 then :i2; when 3 then :i3; when 4 then :i4"
    out << "  when 5 then :i5; when 6 then :i6; when 7 then :i7; when 8 then :i8; when 9 then :i9"
    out << "  else :other; end"
    out << "end"
    out << "def c_str(x)"
    out << "  case x"
    out << "  when 'k0' then 0; when 'k1' then 1; when 'k2' then 2; when 'k3' then 3; when 'k4' then 4"
    out << "  when 'k5' then 5; when 'k6' then 6; when 'k7' then 7; when 'k8' then 8; when 'k9' then 9"
    out << "  else -1; end"
    out << "end"
    out << "class Eq; def initialize(v); @v = v; end; def ==(o); o == @v; end; end"
    out << "res = []"
    out << "res << [:s0, :s4, :s9, :miss, 's0'].map { |v| c_sym(v) }"
    out << "res << [0, 5, 9, -1, 100, 2.0, Eq.new(4)].map { |v| c_int(v) }"
    out << "res << ['k0', 'k3', 'k9', 'nope', :k0].map { |v| c_str(v) }"
    out << "pin = #{rand_int(1, 5)}"
    out << "[[pin, 10, 20], {a: pin, b: 'hi'}, [9, 8]].each do |item|"
    out << "  res << case item"
    out << "  in [^pin, *mid, last] if last > 5 then [:arr, mid, last]"
    out << "  in {a: ^pin, b: String => s} then [:hsh, s]"
    out << "  else :no"
    out << "  end"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 16i. Deep recursion (80..320 frames) + raise unwind + ensure + GC + backtrace depth
  def gen_deep_recursion_unwind
    depth = rand_int(60, 260)
    out = []
    out << "$ens_n = 0"
    out << "def rec(n, do_raise)"
    out << "  return (GC.start; do_raise ? raise('deep_boom') : 0) if n == 0"
    out << "  begin"
    out << "    if n % 7 == 0"
    out << "      1.times { return 1 + rec(n - 1, do_raise) }"
    out << "    else"
    out << "      1 + rec(n - 1, do_raise)"
    out << "    end"
    out << "  ensure"
    out << "    $ens_n += 1 if n % 11 == 0"
    out << "  end"
    out << "end"
    out << "r1 = rec(#{depth}, false)"
    out << "r2 = begin; rec(#{depth}, true); rescue => e; [e.message, e.backtrace.size]; end"
    out << "p [r1, r2, $ens_n]"
    out.join("\n")
  end

  # 16j. Parameter forwarding (...), **nil, &:sym, &method, &proc, &lambda
  def gen_params_forwarding
    out = []
    out << "def target(a, b = 2, *r, c, k:, k2: 9, **kw, &blk)"
    out << "  v = [a, b, r, c, k, k2, kw.sort]"
    out << "  blk ? blk.call(v) : v"
    out << "end"
    out << "def fwd(...); target(...); end"
    out << "def no_kw(a, **nil); a * 2; end"
    out << "def dbl(x); x.is_a?(Array) ? x.size : x * 2; end"
    out << "res = []"
    out << "3.times do |i|"
    out << "  res << fwd(i, 10, 20, 30, k: i + 1, extra: :ok)"
    out << "  res << fwd(i, 99, k: 5) { |v| [:blk, v.size] }"
    out << "  res << fwd(i, 88, k: 6, &method(:dbl))"
    out << "  res << no_kw(i + 3)"
    out << "  res << [1, 2, 3].map(&:to_s)"
    out << "  res << (begin; no_kw(1, a: 2); rescue ArgumentError; :argerr; end)"
    out << "end"
    out << "p res"
    out.join("\n")
  end

  # 16k. Heap-moved locals exercised through every lean local-access instruction
  def gen_heap_env_ops
    out = []
    out << "def run_heap(h, a, k)"
    out << "  i = 0; s = 0; b = nil"
    out << "  6.times do |t|"
    out << "    b = binding if t == 2"
    out << "    eval('i += 5; s += 10', b) if t == 3"
    out << "    s += h[:x].to_i + a[t % 2].to_i + h[k].to_i + i"
    out << "    s += 1 if i < 20"
    out << "    s += 2 unless i < 3"
    out << "    i += 1"
    out << "    GC.start if t == 4" if coin(0.5)
    out << "  end"
    out << "  [s, i, b.local_variable_get(:i)]"
    out << "end"
    out << "p [run_heap({x: 3, y: 4}, [10, 20], :y), run_heap({x: 5, y: 6}, [1, 2], :y)]"
    out.join("\n")
  end

  # 16l. Custom #hash/#eql? keys running Ruby / mutating locals / GC inside hash literals & lookups
  def gen_hash_custom_keys
    out = []
    out << "class K"
    out << "  attr_reader :v"
    out << "  def initialize(v, cb); @v = v; @cb = cb; end"
    out << "  def hash; @cb.call(@v); @v.hash; end"
    out << "  def eql?(o); @cb.call(:eq); o.is_a?(K) && @v == o.v; end"
    out << "end"
    out << "def build(n)"
    out << "  x = 0"
    out << "  cb = ->(tag) { x += 1; GC.start if tag == 2 }"
    out << "  k1 = K.new(1, cb); k2 = K.new(2, cb); k3 = K.new(1, cb)"
    out << "  h = { k1 => :a, k2 => :b }"
    out << "  [x, h.size, h[k3], h[k2]]"
    out << "end"
    out << "p [build(1), build(2), build(3)]"
    out.join("\n")
  end

  # 16m. Chaotic VM stressor: random large locals/args, mid-loop cache/const/visibility/ivar/tracepoint
  # invalidations, nested closures+eval+GC, catch/throw+ensure, and periodic uncaught exceptions (backtrace diff!)
  def gen_chaos_vm
    n_args = rand_int(0, 8)
    n_extra_locs = rand_int(2, 24)
    uncaught = coin(0.15)
    out = []
    out << "C_VAL = #{rand_int(1, 50)}"
    out << "class BaseC"
    out << "  attr_accessor :x, :y"
    out << "  def initialize(x, y); @x = x; @y = y; end"
    out << "  def bump(d); @x += d; block_given? ? yield(@x) : @x; end"
    out << "  def id_me; self; end"
    out << "  def id_arg(v); v; end"
    out << "  def check_iv; (@x || 0) + (@y ? 1 : 0); end"
    out << "end"
    out << "class SubC < BaseC"
    out << "  def bump(d); r = super(d + 1); @y = r if !frozen?; r + C_VAL; end"
    out << "end"

    args = (0...n_args).map { |i| "a#{i}" }
    locs = (0...n_extra_locs).map { |i| "l#{i}" }
    out << "def big_fn(#{args.join(', ')})"
    locs.each_with_index { |l, i| out << "  #{l} = #{i + rand_int(1, 5)}" }
    out << "  s = #{(args + locs.first(4)).join(' + ').then { |x| x.empty? ? '0' : x }}"
    if coin(0.5)
      out << "  b = binding"
      out << "  eval('s += #{rand_int(1, 9)}; #{locs.last} += 2', b)"
    end
    if coin(0.5)
      out << "  p1 = proc { |u| #{locs.first} += u; s + #{locs.first} + #{locs.last} }"
      out << "  s = p1.call(#{rand_int(1, 4)})"
    end
    if coin(0.5)
      out << "  h = {k: s, m: #{locs.last}}"
      out << "  s += h[:k] + h[:m]"
    end
    out << "  GC.start" if coin(0.35)
    if uncaught
      out << "  raise RuntimeError, \"chaos_err:\#{s}\" if s > 0"
    end
    out << "  s + #{locs.last}"
    out << "end"

    out << "def chain(o, depth)"
    out << "  return big_fn(#{(0...n_args).map { |i| "depth + #{i}" }.join(', ')}) if depth <= 0"
    out << "  begin"
    out << "    v = o.bump(depth) { |u| chain(o, depth - 1) + u }"
    out << "    v + o.check_iv + o.id_arg(depth)"
    out << "  ensure"
    out << "    @ens = (@ens || 0) + 1"
    out << "  end"
    out << "end"

    out << "objs = [BaseC.new(1, 2), SubC.new(3, 4)]"
    out << "res = []"
    out << "5.times do |i|"
    out << "  o = objs[i % 2]"
    out << "  res << catch(:bail) do"
    out << "    r = chain(o, #{rand_int(2, 5)})"
    out << "    throw(:bail, [:thrown, r]) if i == 3 && #{coin(0.5)}"
    out << "    [r, o.x, o.id_me.equal?(o)]"
    out << "  end"
    case @rng.rand(5)
    when 0
      out << "  if i == 2; def o.bump(d); super(d * 2); end; end"
    when 1
      out << "  if i == 2; SubC.prepend(Module.new { def bump(d); super(d) + 7; end }); end"
    when 2
      out << "  if i == 2; o.remove_instance_variable(:@y) if o.instance_variable_defined?(:@y); end"
    when 3
      out << "  if i == 2; m_ = is_a?(Module) ? self : self.class; m_.send(:remove_const, :C_VAL) if m_.const_defined?(:C_VAL, false); m_.const_set(:C_VAL, 99); end"
    when 4
      out << "  if i == 2; tp = TracePoint.new(:call, :return) { |_| }; res << tp.enable { o.bump(1) }; end"
    end
    out << "end"
    out << "p [res, @ens]"
    out.join("\n")
  end

  # --- SOLO-ONLY destructive/heavy adversarial templates ---

  # 17. Mid-run core-class redefinition of +, -, ==, [], []=, <<, size, empty?, to_s, each!
  def gen_core_redef_midrun
    target = pick(%i[int_minus int_eq int_to_s arr_aref arr_aset arr_ltlt arr_size arr_empty str_ltlt str_empty hash_aref hash_aset arr_each sym_eq nil_nil])
    out = ["res = []"]
    case target
    when :int_minus
      out << "def work(a, b); [a - b, a - 1]; end"
      out << "3.times { res << work(10, 3) }"
      out << "class Integer; alias __o -; def -(o); __o(o) + 50; end; end"
      out << "3.times { res << work(10, 3) }"
      out << "class Integer; alias - __o; end"
    when :int_eq
      out << "def work(a, b); [a == b, (a == b ? :t : :f)]; end"
      out << "3.times { res << work(1, 2) }"
      out << "class Integer; alias __o ==; def ==(o); !__o(o); end; end"
      out << "3.times { res << work(1, 2) }"
      out << "class Integer; alias == __o; end"
    when :int_to_s
      out << "def work(a); [a.to_s, \"v\#{a}\"]; end"
      out << "3.times { res << work(7) }"
      out << "class Integer; alias __o to_s; def to_s(*x); 'I:' + __o(*x); end; end"
      out << "3.times { res << work(7) }"
      out << "class Integer; alias to_s __o; end"
    when :arr_aref
      out << "def work(a); [a[0], a[1]]; end"
      out << "a = [10, 20]"
      out << "3.times { res << work(a) }"
      out << "class Array; alias __o []; def [](i); __o(i).to_i + 5; end; end"
      out << "3.times { res << work(a) }"
      out << "class Array; alias [] __o; end"
    when :arr_aset
      out << "def work(a); a[0] = 3; a[0]; end"
      out << "a = [1]"
      out << "3.times { res << work(a) }"
      out << "class Array; alias __o []=; def []=(i, v); __o(i, v + 10); end; end"
      out << "3.times { res << work(a) }"
      out << "class Array; alias []= __o; end"
    when :arr_ltlt
      out << "def work; a = [1]; a << 2; a; end"
      out << "3.times { res << work }"
      out << "class Array; alias __o <<; def <<(v); __o(v * 3); end; end"
      out << "3.times { res << work }"
      out << "class Array; alias << __o; end"
    when :arr_size
      out << "def work(a); [a.size, a.length]; end"
      out << "3.times { res << work([1, 2]) }"
      out << "class Array; alias __o size; def size; __o + 10; end; end"
      out << "3.times { res << work([1, 2]) }"
      out << "class Array; alias size __o; end"
    when :arr_empty
      out << "def work(a); [a.empty?, (a.empty? ? :y : :n)]; end"
      out << "3.times { res << work([]) }"
      out << "class Array; alias __o empty?; def empty?; !__o; end; end"
      out << "3.times { res << work([]) }"
      out << "class Array; alias empty? __o; end"
    when :str_ltlt
      out << "def work; s = +'a'; 3.times { s << 'b' }; s; end"
      out << "3.times { res << work }"
      out << "class String; alias __o <<; def <<(o); __o(o).__o('!'); end; end"
      out << "3.times { res << work }"
      out << "class String; alias << __o; end"
    when :str_empty
      out << "def work(s); [s.empty?, (s.empty? ? :y : :n)]; end"
      out << "3.times { res << work('') }"
      out << "class String; alias __o empty?; def empty?; !__o; end; end"
      out << "3.times { res << work('') }"
      out << "class String; alias empty? __o; end"
    when :hash_aref
      out << "def work(h); [h[:a], h[:b]]; end"
      out << "h = {a: 1, b: 2}"
      out << "3.times { res << work(h) }"
      out << "class Hash; alias __o []; def [](k); (__o(k) || 0) + 10; end; end"
      out << "3.times { res << work(h) }"
      out << "class Hash; alias [] __o; end"
    when :hash_aset
      out << "def work(h); h[:a] = 3; h[:a]; end"
      out << "h = {}"
      out << "3.times { res << work(h) }"
      out << "class Hash; alias __o []=; def []=(k, v); __o(k, v + 7); end; end"
      out << "3.times { res << work(h) }"
      out << "class Hash; alias []= __o; end"
    when :arr_each
      out << "def work(a); s = 0; a.each { |x| s += x }; s; end"
      out << "3.times { res << work([1, 2, 3]) }"
      out << "class Array; alias __o each; def each(&b); __o { |x| b.call(x * 10) }; end; end"
      out << "3.times { res << work([1, 2, 3]) }"
      out << "class Array; alias each __o; end"
    when :sym_eq
      out << "def work; [:a == :a, :a == :b]; end"
      out << "3.times { res << work }"
      out << "class Symbol; alias __o ==; def ==(o); !__o(o); end; end"
      out << "3.times { res << work }"
      out << "class Symbol; alias == __o; end"
    when :nil_nil
      out << "def work(x); [x.nil?, (x.nil? ? :y : :n)]; end"
      out << "3.times { res << work(nil) }"
      out << "class NilClass; alias __o nil?; def nil?; false; end; end"
      out << "3.times { res << work(nil) }"
      out << "class NilClass; alias nil? __o; end"
    end
    out << "p res"
    out.join("\n")
  end

  # 18. Deep recursion up to SystemStackError, rescued, then continue running cleanly!
  def gen_stack_overflow_recover
    mode = pick(%i[plain_rec block_rec env_rec])
    out = ["res = []"]
    case mode
    when :plain_rec
      out << "def blow(n); n + blow(n + 1); end"
      out << "begin; blow(0); rescue SystemStackError => e; res << [:caught, e.class]; end"
      out << "res << (1..10).sum"
    when :block_rec
      out << "def blow_blk(n); 1.times { return blow_blk(n + 1) }; end"
      out << "begin; blow_blk(0); rescue SystemStackError => e; res << [:caught_blk, e.class]; end"
      out << "res << [1, 2, 3].map { |x| x * 2 }"
    when :env_rec
      out << "def blow_env(n); f = -> { n }; blow_env(f.call + 1); end"
      out << "begin; blow_env(0); rescue SystemStackError => e; res << [:caught_env, e.class]; end"
      out << "GC.start; res << :alive"
    end
    out << "p res"
    out.join("\n")
  end

  # 19. callcc rarely (solo)
  def gen_callcc_basic
    out = []
    out << "require 'continuation'"
    out << "res = []; cc = nil; i = 0"
    out << "v = callcc { |c| cc = c; :first }"
    out << "res << [v, i]"
    out << "if i < 2; i += 1; cc.call(:\"again_\#{i}\"); end"
    out << "p res"
    out.join("\n")
  end
end

if $PROGRAM_NAME == __FILE__
  seed = (ARGV[0] || 1).to_i
  mode = (ARGV[1] || "batch").to_sym
  kind, code = FuzzGen.new(seed).generate(mode: mode)
  puts "# seed=#{seed} kind=#{kind}"
  puts code
end
