require "sqlite3"
def t(name) = puts("#{name}: #{yield.inspect}")
def e(name) = begin; t(name) { yield }; rescue => x; puts "#{name}: #{x.class}: #{x.message}"; end
db = SQLite3::Database.new(":memory:")
db.execute("create table v (id integer primary key, i integer, r real, s text, b blob, n text)")
rows = [[1, 5, 1.5, "abc", SQLite3::Blob.new("\0\xFFz".b), nil], [2, -2**63, -0.0, "é\0x", SQLite3::Blob.new(""), nil], [3, 2**63 - 1, 1e300, "", SQLite3::Blob.new("q" * 5000), nil]]
rows.each { |r| db.execute("insert into v values (?,?,?,?,?,?)", r) }
t("rows") { db.execute("select * from v order by id").map { |r| r.map { |x| x.is_a?(String) && x.size > 100 ? x.size : x } } }
t("encodings") { db.execute("select s, b from v where id = 1")[0].map(&:encoding) }
t("types") { db.execute("select typeof(i), typeof(r), typeof(s), typeof(b), typeof(n) from v where id = 1") }
e("too big") { db.execute("insert into v (i) values (?)", [2**64]) }
e("bad sql") { db.execute("selec 1") }
e("constraint") { db.execute("insert into v (id) values (1)") }
t("named") { db.execute("select :a + @b", { "a" => 1, "b" => 2 }) }
t("hash") { db.results_as_hash = true; r = db.execute("select id, s from v limit 1"); db.results_as_hash = false; r }
st = db.prepare("select id, r from v where id > ?")
t("statement") { st.bind_params(1); [st.columns, st.types, st.to_a, st.done?, st.readonly?] }
st.close
e("closed") { st.step }
db.create_function("twice", 1) { |f, x| f.result = x * 2 }
t("function") { db.execute("select twice(21), twice(1.5)") }
db.create_function("boom", 0) { |f| raise "from block" }
e("function error") { db.execute("select boom()") }
class Sum; def initialize = @n = 0; def step(x) = @n += x; def finalize = @n; end
db.create_aggregator("total2", 1) { step { |c, x| c[:n] = (c[:n] || 0) + x }; finalize { |c| c.result = c[:n] } } rescue puts("agg: #{$!.class}")
t("aggregate") { db.execute("select total2(id) from v") }
db.collation("rev", Class.new { def compare(a, b) = b <=> a }.new)
t("collation") { db.execute("select id from v order by s collate rev") }
t("transaction") { begin; db.transaction { db.execute("delete from v"); raise "undo" }; rescue; end; db.get_first_value("select count(*) from v") }
t("changes") { db.execute("update v set n = 'x'"); [db.changes, db.total_changes, db.last_insert_row_id] }
t("trace") { l = []; db.trace { |s| l << s }; db.execute("select 1"); db.trace; l }
t("blob") { db.get_first_value("select b from v where id = 1").bytes }
t("many") { db.transaction { 500.times { |i| db.execute("insert into v (i, s) values (?, ?)", [i, "s#{i}"]) } }; db.get_first_row("select count(*), sum(i), max(s) from v where i between 0 and 499") }
db.close
e("closed db") { db.execute("select 1") }
