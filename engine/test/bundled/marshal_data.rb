# Objects whose state is in C cannot be dumped, unless their class says how.
require "openssl"; require "zlib"; require "date"; require "bigdecimal"
def try(o) = Marshal.load(Marshal.dump(o)) rescue [$!.class, $!.message]
p try(OpenSSL::Digest.new("SHA256")), try(Zlib::Deflate.new), try([1, { a: Zlib::Inflate.new }]), try(Date.new(2026, 12, 28)), try(DateTime.new(2026, 1, 2, 3, 4, 5)), try(BigDecimal("1.25"))
class OpenSSL::BN; def _dump_data = to_s; end
p try(OpenSSL::BN.new(5)), Marshal.dump(OpenSSL::BN.new(5))
