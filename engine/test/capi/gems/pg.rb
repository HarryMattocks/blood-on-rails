require "pg"
def t(name) = begin; puts("#{name}: #{yield.inspect}"); rescue Exception => x; puts "#{name}: #{x.class}: #{x.message}"; end
c = PG.connect(host: ENV.fetch("BOR_PG"), dbname: "postgres", user: "bor")
t("simple") { c.exec("select 1 as a, 'é' as b, null as c").to_a }
c.exec("create temp table v (id serial primary key, i bigint, n numeric, f float8, s text, b bytea, t timestamptz, o boolean, a int[], j jsonb)")
c.exec("set timezone = 'UTC'")
t("params") { c.exec_params("insert into v (i, n, f, s, b, t, o, a, j) values ($1,$2,$3,$4,$5,$6,$7,$8,$9) returning id", [2**40, "1.50", 1.5, "é\\\n", { value: "\0\xFF".b, format: 1 }, "2024-02-29 01:02:03.5+00", true, "{1,2}", '{"k": [1]}']).getvalue(0, 0) }
t("row") { r = c.exec("select * from v"); [r.fields, r.values, r.ftype(1), r.fmod(2), r.ntuples, r.cmd_status] }
t("map") { r = c.exec("select i, f, o, s, t, a from v"); r.type_map = PG::BasicTypeMapForResults.new(c); r.values }
t("binary") { r = c.exec_params("select i, f, s, b from v", [], 1); r.type_map = PG::BasicTypeMapForResults.new(c); r.values }
t("encode") { c.type_map_for_queries = PG::BasicTypeMapForQueries.new(c); r = c.exec_params("select $1::int[], $2::float8, $3::text, $4::bool", [[1, nil, 3], 2.25, "x", false]).values; c.type_map_for_queries = PG::TypeMapAllStrings.new; r }
t("prepared") { c.prepare("p", "select $1::int * 2"); 3.times.map { |i| c.exec_prepared("p", [i]).getvalue(0, 0) } }
t("error") { c.exec("select nope") }
t("error fields") { begin; c.exec("insert into v (id) values (1)"); rescue PG::Error => e; [e.class, e.result.error_field(PG::Result::PG_DIAG_SQLSTATE), e.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)]; end }
t("escape") { [c.escape_string("it's"), c.escape_literal("a'b\\"), c.escape_identifier('x"y'), PG::Connection.escape_bytea("\0a"), c.unescape_bytea('\x0061')] }
t("transaction") { begin; c.transaction { |x| x.exec("delete from v"); raise "undo" }; rescue RuntimeError; end; c.exec("select count(*) from v").getvalue(0, 0) }
t("copy in") { c.copy_data("copy v (i, s) from stdin") { 3.times { |i| c.put_copy_data("#{i}\trow#{i}\n") } }; c.exec("select count(*) from v").getvalue(0, 0) }
t("copy out") { o = []; c.copy_data("copy (select i, s from v where s like 'row%' order by i) to stdout") { while (l = c.get_copy_data); o << l; end }; o }
t("copy map") { e = PG::TextEncoder::CopyRow.new; c.copy_data("copy v (i, s) from stdin", e) { c.put_copy_data([7, "a\tb"]) }; c.exec("select s from v where i = 7").getvalue(0, 0) }
t("stream") { c.send_query("select generate_series(1, #{ENV["ROWS"] || 5000}) as g"); c.set_single_row_mode; n = 0; c.get_result.stream_each { |r| n += r["g"].to_i }; n }
t("notify") { c.exec("listen ch"); c.exec("notify ch, 'hi'"); c.wait_for_notify(2) { |ch, _, p| return_value = [ch, p]; $got = return_value }; $got }
t("notice") { o = []; c.set_notice_processor { |m| o << m.lines.first }; c.exec("do $$ begin raise notice 'n%', 1; end $$"); o }
t("threads") { ths = 4.times.map { |i| Thread.new { d = PG.connect(host: ENV.fetch("BOR_PG"), dbname: "postgres", user: "bor"); x = d.exec("select pg_sleep(0.2), #{i}").getvalue(0, 1); d.close; x } }; s = Time.now; v = ths.map(&:value); [v, Time.now - s < 0.7] }
t("cancel") { th = Thread.new { c.exec("select pg_sleep(5)") rescue $!.class }; sleep 0.2; c.cancel; th.value }
t("interrupt") { require "timeout"; s = Time.now; begin; Timeout.timeout(0.2) { c.exec("select pg_sleep(5)") }; rescue Timeout::Error => e; [e.class, Time.now - s < 2]; end }
t("after") { c.reset; c.exec("select 5").getvalue(0, 0) }
t("coders") { [PG::TextDecoder::Array.new.decode('{1,"a b",NULL,{x}}'), PG::TextEncoder::Array.new.encode([1, nil, ["q\"", "r"]]), PG::BinaryEncoder::Int4.new.encode(258), PG::TextDecoder::Numeric.new.decode("1.25"), PG::TextEncoder::Record.new.encode([1, nil, "a b"])] }
t("many") { (ENV["ROWS"] || 200).to_i.times.sum { |i| c.exec_params("select $1::int", [i]).getvalue(0, 0).to_i } }
t("bad connect") { PG.connect(host: "/nonexistent", dbname: "x") }
c.close
t("closed") { c.exec("select 1") }
