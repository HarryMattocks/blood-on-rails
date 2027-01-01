# frozen_string_literal: true
# Work for later, started by compiled code: Job.perform_later, Job.set(wait:, queue:, priority:).perform_later and
# Mailer.action(...).deliver_later, where the app's jobs are kept by Solid Queue. The rows are the ones
# SolidQueue::Job.enqueue writes (the job, and its place among those ready or scheduled), with the arguments as
# ActiveJob serializes them. A job with a limit on how many run at once (limits_concurrency to:, key:, duration:) is
# given its place as Solid Queue 1.7 gives it when the job is queued: the semaphore of its key is made or counted
# down, the place is noted in the job and the job is ready; with no place left it waits among the blocked. Any other
# adapter, a job with callbacks of its own around enqueueing, a limit that drops jobs (on_conflict: :discard), is
# kept for a group, or under a key that is a record or is worked out of more than names, a limit under another Solid
# Queue than 1.7, or an argument ActiveJob would write in a way not done here, is Rails'.
module Bor
  module Jobs
    def show(t) = t.is_a?(Array) && t[0] == :job_set ? "a job to start" : t.is_a?(Array) && t[0] == :mail ? "a mail" : super
    def blood(t) = t.is_a?(Array) && %i[job_set mail].include?(t[0]) ? "i64" : super
    # A piece of text worked out when the program runs; the other pieces are written here.
    Worked = Struct.new(:code)
    def joined(parts) = parts.chunk_while { |a, b| a.is_a?(String) && b.is_a?(String) }.map { |c| c[0].is_a?(String) ? c.join : c[0] }
    def job_facts(k, n, mail: nil)
      shape = Facts::Asks.job_shape(nil, k.name, mail&.name)
      # Not a job compiled code starts: Rails starts it, when the request comes this way.
      return nil unless shape.start_with?("solid/")
      facts.same(["job_shape", k.name, mail&.name], "how #{mail ? "mail of #{mail.name}" : k.name} is queued")
      _, where, pri = shape.split("/")
      place = where == "own" ? (facts.value(["job_place"], "where the queue's database is", "O") or nope("the place of the queue's database", n)) : nil
      queue = facts.value(["job_queue", k.name, mail&.name], "the queue of #{mail ? "mail of #{mail.name}" : k.name}") or nope("the queue of #{k.name}", n)
      zone = facts.value(["job_zone"], "the time zone a job is given", "O") or nope("the time zone a job is given", n)
      limit = shape.split("/")[7].to_s.start_with?("limit:") ? shape.split("/")[7].split(":")[1..].map(&:to_i) : nil
      { place:, queue:, pri: pri == "nil" ? nil : pri.to_i, zone:, prefixed: shape.split("/")[3] == "prefix", limit:, pg: shape.split("/")[6] == "postgresql" }
    end
    def class_call(me, n, args, used)
      k = me.type[1]
      if k.is_a?(Class) && defined?(ActiveJob::Base) && k < ActiveJob::Base && n.block.nil? && !@app.find_def(k, n.name, singleton: true)
        return enqueue_job(k, args, {}, n) if n.name == :perform_later
        if n.name == :set && args.size <= 1
          o = args[0] ? expr(args[0]).lit : {}
          return V.new("0", [:job_set, k], o) if o.is_a?(Hash)
        end
      end
      if k.is_a?(Class) && defined?(ActionMailer::Base) && k < ActionMailer::Base && n.block.nil? && k.action_methods.include?(n.name.to_s) && !@app.find_def(k, n.name, singleton: true)
        return V.new("0", [:mail, k], [n.name.to_s, args])
      end
      super
    end
    # perform_later in a method of the job's own class (def self.request(x) = perform_later(x.id)).
    def free_call(n, args, used)
      k = @fn.kind == :module ? @fn.mod : nil
      return super unless n.name == :perform_later && n.receiver.nil? && n.block.nil? && k.is_a?(Class) && defined?(ActiveJob::Base) && k < ActiveJob::Base && !@app.find_def(k, :perform_later, singleton: true)
      enqueue_job(k, args, {}, n)
    end
    def job_set_call(me, n, args, _used) = n.name == :perform_later && n.block.nil? ? enqueue_job(me.type[1], args, me.lit, n) : nil
    # Mailer.action(args).deliver_later: ActionMailer::MailDeliveryJob with the mailer, the action, how to deliver,
    # and the arguments under `args:`. The mail itself is made when the job runs.
    def mail_call(me, n, args, _used)
      return nil unless %i[deliver_later deliver_later!].include?(n.name) && n.block.nil? && args.size <= 1
      k = me.type[1]
      action, given = me.lit
      o = args[0] ? expr(args[0]).lit : {}
      nope("#{n.name} with these arguments", n) unless o.is_a?(Hash)
      job = k.delivery_job
      nope("#{k.name}, whose mail is delivered by #{job.name}", n) unless job.name == "ActionMailer::MailDeliveryJob"
      parts = ["[#{JSON.generate(k.name)},#{JSON.generate(action)},#{JSON.generate(n.name == :deliver_later ? "deliver_now" : "deliver_now!")},{\"args\":"]
      begin
        parts.concat(job_list(given, n))
      rescue Unsupported => e
        return later!("#{k.name}: #{n.name}, mail (#{e.message[0, 90]})", n)
      end
      parts << ",\"_aj_ruby2_keywords\":[\"args\"]}]"
      enqueue_job(job, nil, o, n, mail: k, ready: parts)
    end
    def enqueue_job(k, arg_nodes, opts, n, mail: nil, ready: nil)
      f = job_facts(k, n, mail:) or return later!(mail ? "#{mail.name}: deliver_later, mail" : "#{k.name}.perform_later, a job", n)
      nope("perform_later with #{(opts.keys - %i[wait queue priority]).join(", ")}", n) unless (opts.keys - %i[wait queue priority]).empty?
      queue = "cx.facts.text(#{f[:queue]})"
      if (q = opts[:queue]) && q.type != :nil
        nope("a queue named when the job is started, where queues have a prefix or the name is worked out", n) unless (q.lit.is_a?(String) || q.lit.is_a?(Symbol)) && !f[:prefixed]
        queue = text(q.lit.to_s)
      end
      pri = f[:pri] ? "Option.Some(#{f[:pri]}i64)" : "Option<i64>.None"
      if (p = opts[:priority]) && p.type != :nil
        nope("a priority that is worked out", n) unless p.lit.is_a?(Integer)
        pri = "Option.Some(#{p.lit}i64)"
      end
      wait = "Option<i64>.None"
      if (w = opts[:wait]) && w.type != :nil
        w = settle(w)
        nope("a job that waits #{show(w.type)}", n) unless %i[span int].include?(w.type)
        wait = "Option.Some(#{w.type == :int ? "(#{w.code} * 1000000)" : w.code})"
      end
      # An argument ActiveJob would write in a way not done here: Rails starts this job.
      key = nil
      parts = begin
        if f[:limit] && !mail && k.concurrency_key.is_a?(Proc)
          # the key is worked out of the arguments: each is worked out once, for the key and for the job
          nope("a limit's key worked out of arguments that are written out as lists or hashes", n) if arg_nodes.any? { |x| [Prism::ArrayNode, Prism::HashNode, Prism::KeywordHashNode, Prism::SplatNode, Prism::BlockArgumentNode].any? { x.is_a?(_1) } }
          vals = arg_nodes.map { held(settle(expr(_1))) }
          key = limit_key(k, vals, n)
          ["[", *vals.each_with_index.flat_map { |v, i| (i.positive? ? [","] : []) + job_value(v, n) }, "]"]
        else
          key = limit_key(k, [], n) if f[:limit] && !mail
          ready || job_list(arg_nodes, n)
        end
      rescue Unsupported => e
        return later!("#{k.name}.perform_later (#{e.message[0, 90]})", n)
      end
      # Every piece is worked out before the text is put together: working one out may itself write text.
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      joined(parts).each { |x| emit "cx.rt.add(#{x.is_a?(Worked) ? x.code : text(x)})" }
      args = hold("cx.rt.done(#{at})", :str)
      place = f[:place] ? "cx.facts.opt(#{f[:place]})" : "Option<rt.S>.None"
      # A job goes with the language it was started in.
      tongue = settle(by_lang { from_ruby(t_lang.to_s) })
      emit "rt.w_job(mut cx.rt, mut cx.w, #{place}, #{text(k.name)}, #{queue}, #{pri}, #{args.code}, #{wait}, #{tongue.code}, cx.facts.opt(#{f[:zone]}), #{key ? key.code : "rt.S { v: 0 }"}, #{f[:limit] ? f[:limit][0] : 0}, #{f[:limit] ? f[:limit][1] * 1_000_000 : 0}, #{f[:pg]})?"
      V.new("true", :bool, true)
    end
    # The key a job's limit is kept under: the job's class, and what limits_concurrency names: a word, or a lambda
    # given the job's arguments (which are then asked for a second time, so they must be names or plain values).
    def limit_key(k, vals, n)
      key = k.concurrency_key
      return V.new(text("#{k.name}/#{key}"), :str) unless key.is_a?(Proc)
      node, file = @app.lambda_node(key)
      v = settle(call_def(Def.new(Compiler::LambdaDef.new(:concurrency_key, node), file, k), nil, vals, n, kind: :module, mod: k))
      nope("a limit's key that is #{show(v.type)}", n) unless %i[str safe].include?(v.type)
      settle(V.new(nil, :str, nil, [from_ruby("#{k.name}/"), v]))
    end
    # One value as the text of its JSON.
    def job_text(v, n)
      parts = job_value(v, n)
      return V.new(text(parts.join), :str) if parts.all?(String)
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      joined(parts).each { |p| emit "cx.rt.add(#{p.is_a?(Worked) ? p.code : text(p)})" }
      hold("cx.rt.done(#{at})", :str)
    end
    # The pieces of a list of arguments as JSON: plain texts written here, and codes of texts worked out when run.
    def job_list(nodes, n)
      out = ["["]
      nodes.each_with_index do |x, i|
        out << "," if i > 0
        nope("a job given arguments spread out of a list", n) if x.is_a?(Prism::SplatNode) || x.is_a?(Prism::BlockArgumentNode)
        # Words after the plain arguments are keywords: ActiveJob notes which.
        out.concat(x.is_a?(Prism::KeywordHashNode) ? job_hash(x, n, "_aj_ruby2_keywords") : job_piece(x, n))
      end
      out << "]"
    end
    def job_hash(x, n, mark)
      nope("a job given a hash with keys that are worked out", n) unless x.elements.all? { _1.is_a?(Prism::AssocNode) && (_1.key.is_a?(Prism::SymbolNode) || _1.key.is_a?(Prism::StringNode)) }
      keys = x.elements.map { _1.key.unescaped }
      nope("a job given a hash with a key of ActiveJob's own, or one twice", n) if keys.any? { _1.start_with?("_aj_") } || keys.uniq.size != keys.size
      syms = x.elements.select { _1.key.is_a?(Prism::SymbolNode) }.map { _1.key.unescaped }
      nope("keywords that are not symbols", n) if mark == "_aj_ruby2_keywords" && syms.size != keys.size
      out = ["{"]
      x.elements.each { |e| out << "#{JSON.generate(e.key.unescaped)}:"; out.concat(job_piece(e.value, n)); out << "," }
      out << "#{JSON.generate(mark)}:#{JSON.generate(syms)}}"
    end
    def job_piece(x, n)
      return job_list(x.elements, n) if x.is_a?(Prism::ArrayNode)
      return job_hash(x, n, "_aj_symbol_keys") if x.is_a?(Prism::HashNode)
      job_value(settle(expr(x)), n)
    end
    def job_value(v, n)
      t = v.type
      return ["null"] if t == :nil
      if opt?(t)
        r, x = tmp, tmp
        code, inner = lines do
          parts = job_value(V.new(x, bare(t)), n)
          at = tmp
          emit "let #{at} = cx.rt.begin()"
          joined(parts).each { |p| emit "cx.rt.add(#{p.is_a?(Worked) ? p.code : text(p)})" }
          hold("cx.rt.done(#{at})", :str).code
        end
        emit "let #{r}: rt.S = #{text("null")}"
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{inner}"
        emit "}"
        return [Worked.new(r)]
      end
      # What a column with words for its values says is the word.
      return job_value(V.new(enum_value(held(v).code, t), :str), n) if t.is_a?(Array) && t[0] == :enum
      # One of several kinds: written as the kind it is; a kind that is not written here is Rails' when it comes.
      if any?(t)
        r = fan(held(v)) do |x|
          job_text(x, n)
        rescue Unsupported
          emit "if true { fail cx.rt.elsewhere(#{q("a job given #{show(x.type)}")}) }"
          V.new("0", :never)
        end
        return [Worked.new(settle(r).code)]
      end
      # A list made while the program runs: each of its things, with commas between.
      if arr?(t)
        all = new_list(:str)
        walk(held(v)) { |x| emit "#{slot(arrays(:str), all)}.push(#{job_text(settle(x), n).code})" }
        call = Prism.parse('x.join(",")').value.statements.body[0]
        return ["[", Worked.new(settle(typed_call(all, call, call.arguments.arguments, true)).code), "]"]
      end
      return job_value(real(v), n) if t == :options
      # A hash made while the program runs: its pairs in their order, and after them which of the keys are symbols.
      if hash?(t)
        nope("a job given a hash with keys that are #{show(t[1])}", n) unless (kinds_of(t[1]) & %i[sym str]).any?
        pairs, syms = new_list(:str), new_list(:str)
        put = ->(l, x) { emit "#{slot(arrays(:str), l)}.push(#{x.code})" }
        items(held(v)) do |pair|
          k, x = spread(pair, 2)
          one = lambda do |w|
            next emit("if true { fail cx.rt.elsewhere(\"a job given a hash with a key that is no word\") }") unless %i[sym str].include?(w.type)
            w = held(w)
            emit "if cx.rt.start_with(#{w.code}, #{text("_aj_")}) { fail cx.rt.elsewhere(\"a job given a hash with a key of ActiveJob's own\") }"
            name = hold("rt.w_json_strict(mut cx.rt, #{w.code})?", :str)
            put.(pairs, settle(V.new(nil, :str, nil, [name, ":", V.new(job_text(settle(x), n).code, :str)])))
            put.(syms, name) if w.type == :sym
          end
          k = held(settle(k))
          any?(k.type) || opt?(k.type) ? fan(k, effect: true) { |w| one.(w); from_ruby(nil) } : one.(k)
        end
        call = Prism.parse('x.join(",")').value.statements.body[0]
        all, own = [pairs, syms].map { |l| settle(typed_call(l, call, call.arguments.arguments, true)) }
        return ["{", Worked.new(hold("(if #{len(pairs)} > 0 { cx.rt.of([#{all.code}, #{text(",")}]) } else { #{text("")} })", :str).code), "\"_aj_symbol_keys\":[", Worked.new(own.code), "]}"]
      end
      case t
      when :bool then [v.lit.nil? ? Worked.new(hold("(if #{v.code} { #{text("true")} } else { #{text("false")} })", :str).code) : v.lit.to_s]
      when :int
        return [v.lit.to_s] if v.lit.is_a?(Integer)
        i = hold(v.code, :int)
        [Worked.new(hold("cx.rt.str(\"${#{i.code}}\")", :str).code)]
      when :str, :safe then [Worked.new(hold("rt.w_json_strict(mut cx.rt, #{v.code})?", :str).code)]
      when :sym
        nope("a job given a symbol that is worked out", n) unless v.lit.is_a?(Symbol)
        [JSON.generate({ "_aj_serialized" => "ActiveJob::Serializers::SymbolSerializer", "value" => v.lit.to_s })]
      else
        if t.is_a?(Array) && t[0] == :obj && t[1].is_a?(String)
          m = @app.model(t[1])
          nope("a job given a #{t[1]}, which is one of several kinds or has a key of its own", n) unless m.descendants.empty? && m.base_class == m && signed_by_id?(m) && defined?(GlobalID) && GlobalID.app
          v = held(v)
          [Worked.new(hold("rt.w_job_record(mut cx.rt, #{text("gid://#{GlobalID.app}/#{m.name}/")}, #{row(v)}.c_id)?", :str).code)]
        else
          nope("a job given #{show(t)}", n)
        end
      end
    end
  end
  class Compiler
    prepend Jobs
  end
  module Facts::Asks
    module_function
    # "solid/same|own/PRIORITY/plain|prefix/..." when a job of this class goes to Solid Queue in the way compiled code
    # writes it; otherwise "no: " and why. For mail the class is the delivery job and `mail` the mailer.
    def job_shape(_app, name, mail = nil)
      k = Object.const_get(name)
      return "no: jobs are kept by #{k.queue_adapter.class.name.to_s.demodulize.delete_suffix("Adapter")}, not by Solid Queue" unless k.queue_adapter.class.name == "ActiveJob::QueueAdapters::SolidQueueAdapter"
      # ActiveJob's own two (the log's tags, and the notice that the log writes down) leave nothing to see. Nor does
      # the error reporter's while it is not switched on: its callback then only runs the block, and its `serialize`
      # only gives what it was given. Switched on, it adds to the job: this answer is then another, and Rails queues.
      quiet = defined?(::Sentry::Rails::ActiveJobExtensions) && !::Sentry.initialized?
      mine = ["/active_job/logging.rb", "/active_job/instrumentation.rb", *("/sentry/rails/railtie.rb" if quiet)]
      return "no: callbacks of the job's own around enqueueing" unless k._enqueue_callbacks.to_a.all? { |c| c.filter.is_a?(Proc) && c.filter.source_location[0].end_with?(*mine) }
      heard = %w[enqueue.active_job enqueue_at.active_job].flat_map { |e| ActiveSupport::Notifications.notifier.listeners_for(e) }.map { |l| l.instance_variable_get(:@delegate) || l }
      return "no: something of the app's listens to jobs being queued" unless heard.all? { |d| d.is_a?(ActiveSupport::LogSubscriber) || d.class.name.to_s.start_with?("ActiveSupport::", "ActiveJob::") }
      limit = k.respond_to?(:concurrency_key) && k.concurrency_key ? job_limit(k) : "free"
      return limit if limit.start_with?("no: ")
      return "no: started only after the transaction" if k.enqueue_after_transaction_commit
      own = { serialize: ActiveJob::Core, enqueue: ActiveJob::Enqueuing, initialize: ActiveJob::Core, queue_name: ActiveJob::QueueName, priority: ActiveJob::QueuePriority }
      return "no: methods of ActiveJob's written anew" unless own.all? { |m, o| k.instance_method(m).owner == o || (m == :initialize && k.instance_method(m).owner == k && mail) || k.instance_method(m).owner.name.to_s.start_with?("ActiveJob::") || (quiet && m == :serialize && k.instance_method(m).owner == ::Sentry::Rails::ActiveJobExtensions) }
      # Without queue_as the name is a block of ActiveJob's own that gives the default.
      own_block = k.queue_name.is_a?(Proc) && !k.queue_name.source_location[0].end_with?("/active_job/queue_name.rb")
      return "no: a queue or a priority worked out for each job" if k.priority.is_a?(Proc) || (own_block && !mail)
      job = mail ? k.new(Object.const_get(mail).name, "x", "deliver_now", args: []) : k.new
      return "no: tables of the queue with names of their own" unless SolidQueue::Job.table_name == "solid_queue_jobs" && SolidQueue::ReadyExecution.table_name == "solid_queue_ready_executions" && SolidQueue::ScheduledExecution.table_name == "solid_queue_scheduled_executions"
      q, main = SolidQueue::Record.connection_db_config, ActiveRecord::Base.connection_db_config
      "solid/#{place_of(q) == place_of(main) ? "same" : "own"}/#{job.priority.inspect}/#{k.queue_name_prefix ? "prefix" : "plain"}/#{I18n.default_locale}/#{defined?(GlobalID) && GlobalID.app}/#{q.adapter}/#{limit}"
    rescue StandardError => e
      "no: #{e.class}"
    end
    # A job with limits_concurrency, where it is Solid Queue 1.7's way of keeping the limit that compiled code keeps:
    # "limit:HOW MANY:SECONDS"; otherwise "no: " and why.
    LIMITS_AS = Gem::Requirement.new("~> 1.7.0")
    def job_limit(k)
      v = Gem.loaded_specs["solid_queue"]&.version
      return "no: a limit on how many run at once, as Solid Queue #{v} keeps it" unless v && LIMITS_AS.satisfied_by?(v)
      return "no: a limit whose jobs are dropped when there is no place" unless k.concurrency_on_conflict.to_s == "block"
      return "no: a limit kept for a group of the job's own naming" unless k.concurrency_group.equal?(ActiveJob::ConcurrencyControls::DEFAULT_CONCURRENCY_GROUP)
      key, to, long = k.concurrency_key, k.concurrency_limit, k.concurrency_duration
      return "no: a limit of #{to.inspect}" unless to.is_a?(Integer) && to.between?(1, 1_000_000)
      return "no: a limit kept for #{long.inspect}" unless (long.is_a?(ActiveSupport::Duration) || long.is_a?(Integer)) && long.to_i.positive? && long.to_i == long
      return "no: a limit under a key that is #{key.class}" unless key.is_a?(String) || key.is_a?(Symbol) || (key.is_a?(Proc) && key.lambda?)
      "limit:#{to}:#{long.to_i}"
    end
    def job_queue(_app, name, mail = nil)
      k = Object.const_get(name)
      (mail ? k.new(Object.const_get(mail).name, "x", "deliver_now", args: []) : k.new).queue_name
    end
    def job_zone(_app) = Time.zone&.name
    def job_place(_app) = place_of(SolidQueue::Record.connection_db_config)
  end
end
