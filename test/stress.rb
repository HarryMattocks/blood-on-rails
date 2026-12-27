# Both engines write the same file at once; every acknowledged write must survive and the file must stay sound.
require "net/http"; require "socket"; require "sqlite3"; require "nokogiri"
port, pid = 4600, nil
base = "http://localhost:#{port}"
db = ENV["DB"]
UA = {"User-Agent"=>"curl/8"}
def session(port)
  h = Net::HTTP.start("localhost", port); r = h.get("/products/new", UA)
  [h, r["set-cookie"].split(";")[0], Nokogiri::HTML5(r.body).at_css("[name=authenticity_token]")["value"]]
end
secs = 12; ok = Hash.new(0); codes = Hash.new(0); m = Mutex.new
th = 8.times.map { |t| Thread.new {
  h, c, tok = session(port); i = 0; stop = Time.now + secs
  while Time.now < stop
    i += 1; name = "s#{t}-#{i}"
    hd = UA.merge("Cookie"=>c, "Content-Type"=>"application/x-www-form-urlencoded")
    hd["Range"] = "bytes=0-" if t.odd?   # odd threads are answered by Rails, even ones natively
    r = h.post("/products", URI.encode_www_form("authenticity_token"=>tok, "product[name]"=>name, "product[price]"=>"1.5"), hd)
    m.synchronize { codes[[t.odd? ? :rails : :native, r.code]] += 1; ok[name] = 1 if r.code == "302" }
    r = h.get("/products/#{r["location"][/\d+$/]}", UA.merge("Cookie"=>c)) if r["location"]
    m.synchronize { codes[:lost_read] += 1 unless r.body.include?(name) } if r.code == "200"
  end } }
th.each(&:join)
d = SQLite3::Database.new(db)
names = d.execute("select name, count(*) from products where name like 's%-%' group by name").to_h
puts "answers: #{codes}", "acknowledged #{ok.size}, stored #{names.size}, missing #{(ok.keys - names.keys).size}, doubled #{names.count { |_, n| n > 1 }}, stored but not acknowledged #{(names.keys - ok.keys).size}"
puts "integrity: #{d.execute("pragma integrity_check").flatten}"
