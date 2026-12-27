# The numbers are this engine's own under CRuby's names: a page is counted as 1638 slots of 40 bytes, every collection
# is a major one, objects never move and one heap holds them all.
module GC
  INTERNAL_CONSTANTS = {
    DEBUG: false, BASE_SLOT_SIZE: 40, RVALUE_OVERHEAD: 0, RVALUE_SIZE: 40, HEAP_PAGE_OBJ_LIMIT: 1638, HEAP_PAGE_BITMAP_SIZE: 208,
    HEAP_PAGE_SIZE: 65536, SIZE_POOL_COUNT: 5, RVARGC_MAX_ALLOCATE_SIZE: 640, RVALUE_OLD_AGE: 3
  }.freeze
  OPTS = %w[USE_RGENGC RGENGC_ESTIMATE_OLDMALLOC GC_ENABLE_LAZY_SWEEP GC_COMPACTION_SUPPORTED].freeze
  @__stress = false
  @__auto_compact = false
  @__compactions = 0
  @__minors = 0
  @__minor = @__lazy = false

  def garbage_collect(full_mark: true, immediate_mark: true, immediate_sweep: true) = GC.__run

  class << self
    def start(full_mark: true, immediate_mark: true, immediate_sweep: true)
      @__minor = !full_mark
      @__lazy = !immediate_sweep
      @__minors += 1 if @__minor
      __run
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
      __run
      latest_compact_info
    end

    def verify_compaction_references(toward: nil, double_heap: false, expand_heap: false) = compact

    def verify_internal_consistency = nil

    def latest_compact_info = { considered: {}, moved: {}, moved_up: {}, moved_down: {} }

    def stat(what = nil)
      # Programs that count objects ask for this one all the time.
      return __made if what == :total_allocated_objects
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what

      __told(what, __stat)
    end

    def stat_heap(heap = nil, what = nil)
      if heap.nil?
        raise TypeError, "non-hash given" unless what.nil? || Hash === what

        what ||= {}
        5.times { |i| __told(what[i] ||= {}, __heap(i)) }
        return what
      end
      raise TypeError, "heap_name must be nil or an Integer" unless Integer === heap
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what
      raise ArgumentError, "size pool index out of range" unless heap.between?(0, 4)

      __told(what, __heap(heap))
    end

    def latest_gc_info(what = nil)
      raise TypeError, "non-hash or symbol given" unless what.nil? || Symbol === what || Hash === what

      __told(what, __info(__by_hand, need_major_by: nil, state: :none))
    end

    def __info(by_hand, need_major_by: (short = true; nil), state: nil)
      info = { major_by: count == 0 ? nil : by_hand ? (:force unless @__minor) : :nofree, need_major_by: need_major_by, gc_by: count == 0 ? nil : by_hand ? :method : :newobj,
               have_finalizer: false, immediate_sweep: !(by_hand && @__lazy), state: state, weak_references_count: 0, retained_weak_references_count: 0 }
      short ? info.except(:need_major_by, :state) : info
    end

    private

    # One number by its name, or all of them put into a hash.
    def __told(what, all)
      return (what || {}).merge!(all) unless Symbol === what

      all.fetch(what) { raise ArgumentError, "unknown key: #{what}" }
    end

    def __pages(slots) = (slots + 1637) / 1638

    def __stat
      slots, free, marked, due, bytes, marking, sweeping, made = __numbers
      pages = __pages(slots)
      { count: count, time: (marking + sweeping) / 1_000_000, marking_time: marking / 1_000_000, sweeping_time: sweeping / 1_000_000,
        heap_allocated_pages: pages, heap_sorted_length: pages, heap_allocatable_pages: 0, heap_available_slots: slots,
        heap_live_slots: slots - free, heap_free_slots: free, heap_final_slots: due, heap_marked_slots: marked, heap_eden_pages: pages,
        heap_tomb_pages: 0, total_allocated_pages: pages, total_freed_pages: 0, total_allocated_objects: made,
        total_freed_objects: made - slots + free, malloc_increase_bytes: bytes, malloc_increase_bytes_limit: 16_777_216,
        minor_gc_count: @__minors, major_gc_count: count - @__minors, compact_count: @__compactions, read_barrier_faults: 0, total_moved_objects: 0,
        remembered_wb_unprotected_objects: 0, remembered_wb_unprotected_objects_limit: 0, old_objects: 0, old_objects_limit: 0,
        oldmalloc_increase_bytes: bytes, oldmalloc_increase_bytes_limit: 16_777_216 }
    end

    def __heap(i)
      slots, free, *, made = i == 0 ? __numbers : [0, 0, 0]
      { slot_size: 40 << i, heap_allocatable_pages: 0, heap_eden_pages: __pages(slots), heap_eden_slots: slots, heap_tomb_pages: 0,
        heap_tomb_slots: 0, total_allocated_pages: __pages(slots), total_freed_pages: 0, force_major_gc_count: 0,
        force_incremental_marking_finish_count: 0, total_allocated_objects: made, total_freed_objects: made - slots + free }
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

        GC.__records.map do |at, took, live, slots, by_hand|
          { GC_FLAGS: GC.__info(by_hand), GC_TIME: took / 1e9, GC_INVOKE_TIME: at / 1e9, HEAP_USE_SIZE: live * 40, HEAP_TOTAL_SIZE: slots * 40,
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
