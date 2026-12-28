# frozen_string_literal: true

# Generates a batch file of N programs (mix of FuzzGen and SeedPool mutations) in one Ruby start.
# Usage: ruby gen_batch.rb START_SEED COUNT MODE SEED_RATIO OUT_BATCH OUT_META
require_relative "gen"
require_relative "seeds"

start_seed = (ARGV[0] || 1).to_i
count      = (ARGV[1] || 200).to_i
mode       = (ARGV[2] || "batch").to_sym
seed_ratio = (ARGV[3] || "0.15").to_f
out_batch  = ARGV[4] or abort("missing OUT_BATCH")
out_meta   = ARGV[5] or abort("missing OUT_META")

pool = seed_ratio > 0.0 && mode == :batch ? SeedPool.new : nil

File.open(out_batch, "wb") do |bf|
  File.open(out_meta, "wb") do |mf|
    count.times do |i|
      s = start_seed + i
      use_seed = pool && !pool.snippets.empty? && ((s * 2654435761) & 0xffff) < (seed_ratio * 65536).to_i
      kind = nil
      code = nil
      if use_seed
        kind, code = pool.mutate(s)
      end
      if code.nil?
        kind, code = FuzzGen.new(s).generate(mode: mode)
      end
      bytes = code.encode("utf-8").b
      bf.write("#{s}\t#{bytes.bytesize}\n")
      bf.write(bytes)
      bf.write("\n")
      mf.write("#{s}\t#{kind}\n")
    end
  end
end
