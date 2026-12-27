require "msgpack"
require "bcrypt"
require "puma"
require "puma/puma_http11"
require "openssl"
require "json"
require "zlib"
require "digest"
require "yaml"
require "date"
require "bigdecimal"
def t(name) = begin; puts("#{name}: #{yield.inspect}"); rescue => x; puts "#{name}: #{x.class}: #{x.message}"; end
v = { "a" => [1, -1, 2**63, -2**63, 1.5, nil, true, false], "s" => "é", :sym => "b".b * 300, 5 => { "x" => [] } }
t("msgpack") { MessagePack.unpack(v.to_msgpack) == v.transform_keys { |k| k.is_a?(Symbol) ? k.to_s : k } }
t("msgpack bytes") { v.to_msgpack.unpack1("H*")[0, 80] }
t("msgpack short") { MessagePack.unpack("\x93\x01") }
t("msgpack ext") { f = MessagePack::Factory.new; f.register_type(1, Date, packer: ->(d) { d.iso8601 }, unpacker: ->(s) { Date.iso8601(s) }); f.load(f.dump([Date.new(2024, 2, 29)])).map(&:to_s) }
t("msgpack stream") { u = MessagePack::Unpacker.new; o = []; u.feed_each([1, "a", [2]].map(&:to_msgpack).join[0..-1]) { |x| o << x }; o }
h = BCrypt::Password.new("$2a$04$Q3KJcUHGEP7mSrC5zXTjlOYBpDPAB7BY0JvHtcHOqEDaIVYXHDHkG") rescue nil
t("bcrypt") { x = BCrypt::Password.create("secret", cost: 4); [x == "secret", x == "no", x.cost, x.size] }
t("bcrypt engine") { BCrypt::Engine.hash_secret("secret", "$2a$04$abcdefghijklmnopqrstuu") }
t("bcrypt bad") { BCrypt::Password.new("nope") }
t("puma") { q = Puma::HttpParser.new; e = {}; r = "GET /a%20b?x=1#f HTTP/1.1\r\nHost: h\r\nX-Two: a\r\nContent-Length: 0\r\n\r\nrest"; n = q.execute(e, r, 0); [n, q.finished?, q.error?, q.body, e.sort] }
t("puma bad") { Puma::HttpParser.new.execute({}, "GET / HTTP/1.1\r\n\x01bad\r\n\r\n", 0) }
t("puma long") { Puma::HttpParser.new.execute({}, "GET /#{"a" * 20_000} HTTP/1.1\r\n\r\n", 0) }
key = OpenSSL::PKey::RSA.new(1024)
t("rsa") { s = key.sign("SHA256", "data"); [key.public_key.verify("SHA256", s, "data"), key.verify("SHA256", s, "dat"), s.size] }
t("rsa pem") { OpenSSL::PKey.read(key.to_pem).n == key.n }
t("ec") { k = OpenSSL::PKey::EC.generate("prime256v1"); k.dsa_verify_asn1("d" * 32, k.dsa_sign_asn1("d" * 32)) }
t("aes") { c = OpenSSL::Cipher.new("aes-256-gcm").encrypt; c.key = "k" * 32; c.iv = "i" * 12; c.auth_data = "ad"; x = c.update("hello") + c.final; d = OpenSSL::Cipher.new("aes-256-gcm").decrypt; d.key = "k" * 32; d.iv = "i" * 12; d.auth_tag = c.auth_tag; d.auth_data = "ad"; [x.unpack1("H*"), c.auth_tag.unpack1("H*"), d.update(x) + d.final] }
t("aes bad") { d = OpenSSL::Cipher.new("aes-256-gcm").decrypt; d.key = "k" * 32; d.iv = "i" * 12; d.auth_tag = "x" * 16; d.update("abc") + d.final }
t("hmac") { OpenSSL::HMAC.hexdigest("SHA256", "k", "d") }
t("pbkdf2") { OpenSSL::KDF.pbkdf2_hmac("p", salt: "s", iterations: 1000, length: 16, hash: "sha256").unpack1("H*") }
t("digests") { [OpenSSL::Digest.hexdigest("SHA512", "a")[0, 20], Digest::MD5.hexdigest("a"), Digest::SHA1.base64digest("a"), Digest::SHA256.new.update("a").update("b").hexdigest] }
t("cert") { c = OpenSSL::X509::Certificate.new; c.version = 2; c.serial = 7; c.subject = c.issuer = OpenSSL::X509::Name.parse("/CN=a/O=b"); c.public_key = key.public_key; c.not_before = Time.at(0); c.not_after = Time.at(10**9); f = OpenSSL::X509::ExtensionFactory.new(c, c); c.add_extension(f.create_extension("basicConstraints", "CA:TRUE", true)); c.sign(key, "SHA256"); d = OpenSSL::X509::Certificate.new(c.to_der); [d.verify(key), d.subject.to_s, d.serial.to_i, d.not_after, d.extensions.map(&:to_s)] }
t("asn1") { OpenSSL::ASN1.decode(OpenSSL::ASN1::Sequence([OpenSSL::ASN1::Integer(2**70), OpenSSL::ASN1::UTF8String("é")]).to_der).value.map { |x| x.value.to_s } }
t("bn") { [OpenSSL::BN.new("123456789012345678901234567890").mod_exp(3, 1_000_007).to_i, OpenSSL::BN.new(2**100).to_s(16)] }
t("json") { [JSON.parse('{"a":[1,2.5,-3e2,null,true,"\u00e9\n"],"b":{}}'), JSON.generate({ a: [1, 2.5, nil], "b" => "é\n\"" }), JSON.pretty_generate([1, { a: [] }])] }
t("json bad") { JSON.parse("[1,") }
t("json big") { JSON.parse("[#{(1..500).to_a.join(",")}, 123456789012345678901234567890, 1.0e400]")[-2..] }
t("zlib") { z = Zlib::Deflate.deflate("abc" * 1000); [z.size, Zlib::Inflate.inflate(z).size, Zlib.crc32("abc"), Zlib.gunzip(Zlib.gzip("hey"))] }
t("zlib bad") { Zlib::Inflate.inflate("nope") }
t("yaml") { [YAML.load("a: [1, 2.5, ~, yes]\nb: |\n  x\n  y\nd: 2024-01-02\n", permitted_classes: [Date]), { "k" => [1, "two", nil, 1.5, :s], "m" => "a: b\nc" }.to_yaml] }
t("yaml bad") { YAML.load("a: [1") }
t("date") { d = Date.new(2024, 2, 29); [d >> 12, d + 1, d.cwday, d.jd, Date.parse("3rd Feb 2001").to_s, DateTime.new(2001, 2, 3, 4, 5, 6.5).to_s, Date.strptime("2001-04", "%Y-%j").to_s, (Date.new(2024, 3, 1) - d), d.strftime("%a %d %b %G-W%V")] }
t("date bad") { Date.parse("nonsense") }
t("bigdecimal") { a = BigDecimal("1.1"); [a + BigDecimal("2.2"), (a / 3).round(20).to_s, a.to_s("F"), BigDecimal("1e-400").exponent, BigDecimal("2").sqrt(20).round(18).to_s, a.to_r, BigDecimal("NaN").nan?, a == 1.1r, a.hash == BigDecimal("1.10").hash] }
t("bigdecimal bad") { BigDecimal("x") }
