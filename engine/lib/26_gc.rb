# The numbers are this engine's own under CRuby's names: a page is counted as 1638 slots of 40 bytes, an object is old
# once it has outlived a major collection or two minor ones, objects never move and one heap holds them all.
module GC
  INTERNAL_CONSTANTS = {
    DEBUG: false, BASE_SLOT_SIZE: 40, RVALUE_OVERHEAD: 0, RVALUE_SIZE: 40, HEAP_PAGE_OBJ_LIMIT: 1638, HEAP_PAGE_BITMAP_SIZE: 208,
    HEAP_PAGE_SIZE: 65536, SIZE_POOL_COUNT: 5, RVARGC_MAX_ALLOCATE_SIZE: 640, RVALUE_OLD_AGE: 3
  }.freeze
  OPTS = %w[USE_RGENGC RGENGC_ESTIMATE_OLDMALLOC GC_ENABLE_LAZY_SWEEP GC_COMPACTION_SUPPORTED].freeze
  @__stress = false
  @__auto_compact = false
  @__compactions = 0
  @__lazy = false
  MAJOR_BY__ = [nil, :force, :nofree, :oldgen].freeze
  STAT__ = %i[
    count time marking_time sweeping_time heap_allocated_pages heap_sorted_length heap_allocatable_pages heap_available_slots
    heap_live_slots heap_free_slots heap_final_slots heap_marked_slots heap_eden_pages heap_tomb_pages total_allocated_pages
    total_freed_pages total_allocated_objects total_freed_objects malloc_increase_bytes malloc_increase_bytes_limit
    minor_gc_count major_gc_count compact_count read_barrier_faults total_moved_objects remembered_wb_unprotected_objects
    remembered_wb_unprotected_objects_limit old_objects old_objects_limit oldmalloc_increase_bytes oldmalloc_increase_bytes_limit
  ].freeze
  HEAP__ = %i[
    slot_size heap_allocatable_pages heap_eden_pages heap_eden_slots heap_tomb_pages heap_tomb_slots total_allocated_pages
    total_freed_pages force_major_gc_count force_incremental_marking_finish_count total_allocated_objects total_freed_objects
  ].freeze
  private_constant :MAJOR_BY__, :STAT__, :HEAP__

  def garbage_collect(full_mark: true, immediate_mark: true, immediate_sweep: true) = GC.start(full_mark:, immediate_mark:, immediate_sweep:)

  class << self
    def start(full_mark: true, immediate_mark: true, immediate_sweep: true)
      @__lazy = !immediate_sweep
      __run(full_mark)
    end

    def stress = @__stress

    def stress=(flag)
      @__stress = flag
      self.__stress = flag
    end

    def auto_compact = @__auto_compact

    def auto_compact=(flag)
      @__auto_compact = flag ? true : false
    end

    def compact
      @__compactions += 1
      __run(true)
      latest_compact_info
    end

    def verify_compaction_references(toward: nil, double_heap: false, expand_heap: false) = compact

    def verify_internal_consistency = nil

    def latest_compact_info = { considered: {}, moved: {}, moved_up: {}, moved_down: {} }

    def stat(what = nil)
      # Programs that count objects ask for this one all the time.
      return __made if what == :total_allocated_objects
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what

      __numbers(what, STAT__, nil)
    end

    def stat_heap(heap = nil, what = nil)
      if heap.nil?
        raise TypeError, "non-hash given" unless what.nil? || Hash === what

        what ||= {}
        i = 0
        while i < 5
          __fill(what[i] ||= {}, HEAP__, i)
          i += 1
        end
        return what
      end
      raise TypeError, "heap_name must be nil or an Integer" unless Integer === heap
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what
      raise ArgumentError, "size pool index out of range" unless heap.between?(0, 4)

      __numbers(what, HEAP__, heap)
    end

    def latest_gc_info(what = nil)
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what

      by_hand, why, weak, kept, due = __last
      all = __info(by_hand, why, weak, kept, need_major_by: MAJOR_BY__[due], state: :none)
      return (what || {}).merge!(all) unless Symbol === what

      all.fetch(what) { raise ArgumentError, "unknown key: #{what}" }
    end

    def __info(by_hand, why, weak, kept, need_major_by: (short = true; nil), state: nil)
      info = { major_by: MAJOR_BY__[why], need_major_by:, gc_by: count == 0 ? nil : by_hand ? :method : @__stress ? :stress : :newobj,
               have_finalizer: false, immediate_sweep: !(by_hand && @__lazy), state:, weak_references_count: weak, retained_weak_references_count: kept }
      short ? info.except(:need_major_by, :state) : info
    end

    # What the environment asks for, told with -w. The collector goes by the two about old objects. The others are about
    # pages and malloc, which it does not count by.
    def __parameters
      warn("The environment variable RUBY_GC_HEAP_INIT_SLOTS is deprecated; use environment variables RUBY_GC_HEAP_%d_INIT_SLOTS instead", category: :deprecated) if ENV["RUBY_GC_HEAP_INIT_SLOTS"] && Warning[:deprecated]
      __size("RUBY_GC_HEAP_FREE_SLOTS", 4096)
      5.times { |i| __size("RUBY_GC_HEAP_#{i}_INIT_SLOTS", 10_000) }
      __ratio("RUBY_GC_HEAP_GROWTH_FACTOR", 1.8, 1.0)
      __size("RUBY_GC_HEAP_GROWTH_MAX_SLOTS", 0)
      least = __ratio("RUBY_GC_HEAP_FREE_SLOTS_MIN_RATIO", 0.2, 0.0, 1.0)
      most = __ratio("RUBY_GC_HEAP_FREE_SLOTS_MAX_RATIO", 0.65, least, 1.0)
      __ratio("RUBY_GC_HEAP_FREE_SLOTS_GOAL_RATIO", 0.4, least, most, true)
      factor = __ratio("RUBY_GC_HEAP_OLDOBJECT_LIMIT_FACTOR", 2.0, 0.0, 0.0, true)
      ratio = __ratio("RUBY_GC_HEAP_REMEMBERED_WB_UNPROTECTED_OBJECTS_LIMIT_RATIO", 0.01, 0.0, 0.0, true)
      __tune((factor if ENV["RUBY_GC_HEAP_OLDOBJECT_LIMIT_FACTOR"]), ratio)
      { "MALLOC" => [16, 32, 1.4], "OLDMALLOC" => [16, 128, 1.2] }.each do |name, (low, high, growth)|
        __size("RUBY_GC_#{name}_LIMIT", low << 20)
        __size("RUBY_GC_#{name}_LIMIT_MAX", high << 20)
        __ratio("RUBY_GC_#{name}_LIMIT_GROWTH_FACTOR", growth, 1.0)
      end
    end

    private

    # One number by its name, or all of them put into a hash.
    def __numbers(what, names, heap)
      return __fill(what || {}, names, heap) unless Symbol === what

      __fill({}, names, heap).fetch(what) { raise ArgumentError, "unknown key: #{what}" }
    end

    def __note(text) = $VERBOSE && $stderr.write("#{text}\n")

    # get_envparam_size of gc.c.
    def __size(name, usual)
      given = ENV[name]
      return if given.nil? || given.empty?

      parts = /\A\s*([-+]?(?:0[xX]\h+|\d+))([kKmMgG]?)\s*\z/.match(given)
      return __note("invalid string for #{name}: #{given}") unless parts

      size = Integer(parts[1], exception: false) || parts[1].to_i
      unit = { "k" => 10, "m" => 20, "g" => 30 }[parts[2].downcase]
      return __note("#{name}=#{given} is ignored because it overflows") if unit && size.abs > (2**63 - 1) >> unit

      size <<= unit if unit
      __note("#{name}=#{size} (default value: #{usual})#{" is ignored because it must be greater than 0." unless size > 0}")
    end

    # get_envparam_double: gives the ratio to use.
    def __ratio(name, usual, low, high = 0.0, zero = false)
      given = ENV[name]
      return usual if given.nil? || given.empty?

      ratio = Float(given.sub(/\A\s*([-+]?)\./, '\10.').sub(/\.\z/, ""), exception: false)
      if ratio.nil? || given.match?(/_|\s\z/)
        __note("invalid string for #{name}: #{given}")
        return usual
      end
      wrong = if zero && ratio == 0 then nil
              elsif ratio <= low then format(" is ignored because it must be greater than %f.", low)
              elsif high != 0 && ratio > high then format(" is ignored because it must be lower than %f.", high)
              end
      __note(format("%s=%f (default value: %f)%s", name, ratio, usual, wrong))
      wrong ? usual : ratio
    end
  end

  module Profiler
    class << self
      def enabled? = GC.__watched?

      def enable
        GC.__watch = true
        nil
      end

      def disable
        GC.__watch = false
        nil
      end

      def clear = GC.__forget

      def raw_data
        return unless enabled?

        GC.__records.map do |at, took, live, slots, *why|
          { GC_FLAGS: GC.__info(*why), GC_TIME: took / 1e9, GC_INVOKE_TIME: at / 1e9, HEAP_USE_SIZE: live * 40, HEAP_TOTAL_SIZE: slots * 40,
            HEAP_TOTAL_OBJECTS: slots, MOVED_OBJECTS: 0, GC_IS_MARKED: true }
        end
      end

      def total_time = enabled? ? GC.__records.sum(0.0) { |run| run[1] / 1e9 } : 0.0

      def result
        runs = enabled? ? GC.__records : []
        return "" if runs.empty?

        text = "GC #{GC.count} invokes.\nIndex    Invoke Time(sec)       Use Size(byte)     Total Size(byte)         Total Object                    GC Time(ms)\n"
        runs.each_with_index do |(at, took, live, slots), i|
          text << format("%5d %19.3f %20d %20d %20d %30.20f\n", i + 1, at / 1e9, live * 40, slots * 40, slots, took / 1e9 * 1000)
        end
        text
      end

      def report(out = $stdout)
        out.write(result) if enabled? && !GC.__records.empty?
        nil
      end
    end
  end
end
