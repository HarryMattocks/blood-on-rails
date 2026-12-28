# Sockets, after CRuby's ext/socket: what each method checks and how it waits. The system calls are in src/socket.blood
# and c/os_socket.c. All of it is there once "socket" is required.
RubyVM::FrozenCore.built_in["socket.so"] = lambda do
  class SocketError < StandardError; end

  class BasicSocket < IO
    @lookup = false

    class << self
      def do_not_reverse_lookup = !BasicSocket.__lookup
      def do_not_reverse_lookup=(value)
        BasicSocket.__lookup = !value
      end
      def __lookup = @lookup
      def __lookup=(value)
        @lookup = value
      end

      def for_fd(number)
        number = Integer.__int32(number)
        kind = IO.__net_is(number)
        Errno.__fail(-kind, "fstat(2)") if kind < 0
        Errno.__fail(Errno::EBADF::Errno, "not a socket file descriptor") if kind == 0
        __alloc.__adopt(number)
      end
    end

    # Take a descriptor over, as a stream of bytes that is not buffered.
    def __adopt(number)
      __net_adopt(number)
      binmode
      @__lookup = BasicSocket.__lookup
      self
    end

    def __fd = (number = __descriptor) < 0 ? raise(IOError, "closed stream") : number

    def do_not_reverse_lookup
      __fd
      !@__lookup
    end

    def do_not_reverse_lookup=(value)
      __fd
      @__lookup = !value
    end

    def shutdown(how = nil)
      how = how.nil? ? Socket::SHUT_RDWR : Socket.__number(:shut, how)
      unless [Socket::SHUT_RD, Socket::SHUT_WR, Socket::SHUT_RDWR].include?(how)
        raise ArgumentError, "`how' should be either :SHUT_RD, :SHUT_WR, :SHUT_RDWR"
      end
      got = IO.__net_call(3, __fd, how, 0, nil)
      Errno.__fail(-got, "shutdown(2)") if got < 0
      0
    end

    def close_read
      IO.__net_call(3, __fd, 0, 0, nil)
      __net_drop(1) == 0 ? close : nil
    end

    def close_write
      number = __fd
      flush
      return close if __net_drop(0) & 1 == 0

      IO.__net_call(3, number, 1, 0, nil)
      __net_drop(2)
      nil
    end

    # ---------- options ----------

    INT0__ = [0].pack("i").freeze
    INT1__ = [1].pack("i").freeze

    def __family = @__family ||= (name = IO.__net_name(__fd, false); Integer === name ? 0 : IO.__net_parts(name)[0])
    def __type = __option_of(Socket::SOL_SOCKET, Socket::SO_TYPE, "getsockopt(SO_TYPE)").unpack1("i")

    def __option_of(level, option, what)
      fd = __descriptor
      raise IOError, "closed stream" if fd < 0

      got = IO.__net_option(fd, level, option)
      Integer === got ? Errno.__fail(-got, what) : got
    end

    def setsockopt(level, option = (one = true; nil), value = (two = true; nil))
      if one then level, option, value = level.level, level.optname, level.data
      elsif two then raise ArgumentError, "wrong number of arguments (given 2, expected 3)"
      end
      number = __descriptor
      raise IOError, "closed stream" if number < 0

      level = Integer === level ? Integer.__int32(level) : Socket.__level(__family, level)
      option = Integer === option ? Integer.__int32(option) : Socket.__option(__family, level, option)
      value = if value == true then INT1__
              elsif value == false then INT0__
              elsif Integer === value
                v = Integer.__int32(value)
                v == 0 ? INT0__ : v == 1 ? INT1__ : [v].pack("i")
              else Errno.__str(value)
              end
      got = IO.__net_call(4, number, level, option, value)
      Errno.__fail(-got, __about("setsockopt(2)")) if got < 0
      0
    end

    def getsockopt(level, option)
      fam = @__family || __family
      level = Integer === level ? Integer.__int32(level) : Socket.__level(fam, level)
      option = Integer === option ? Integer.__int32(option) : Socket.__option(fam, level, option)
      Socket::Option.__made(fam, level, option, __option_of(level, option, __about("getsockopt(2)")))
    end

    def __about(what) = (path = @__path) ? "#{what} for #{Socket.__plain(path)}" : what

    # ---------- names ----------

    def __name_of(peer)
      got = IO.__net_name(__fd, peer)
      Integer === got ? Errno.__fail(-got, peer ? "getpeername(2)" : "getsockname(2)") : got
    end

    def getsockname = __name_of(false)
    def getpeername = __name_of(true)
    def local_address = __address(__name_of(false))
    def remote_address = __address(__name_of(true))
    def __address(name) = Addrinfo.__made(name, IO.__net_parts(name)[0], __type, 0)

    if RUBY_PLATFORM.include?("linux")
      def getpeereid = __option_of(Socket::SOL_SOCKET, Socket::SO_PEERCRED, "getsockopt(SO_PEERCRED)").unpack("iII").last(2)
    else
      def getpeereid
        got = IO.__net_option(__fd, 0, Socket::LOCAL_PEERCRED)
        Errno.__fail(-got, "getpeereid(3)") if Integer === got
        got.unpack("IIsx2I").values_at(1, 3)
      end
    end

    # ---------- waiting ----------

    # Wait until it can go on. When the stream's own timeout is over, the call fails as it would have.
    def __until(events, what) = __await(events, nil) || Errno.__fail(Errno::EAGAIN::Errno, what)

    # ---------- sending ----------

    def send(text, flags, to = nil)
      text = Errno.__str(text)
      to = Socket.__sockaddr(to) unless to.nil?
      __send_out(text, Integer.__int32(flags), to, nil, to ? "sendto(2)" : "send(2)")
    end

    def __send_out(text, flags, to, controls, what)
      until (got = IO.__net_send(__fd, text, flags, to, controls))
        __until(WRITABLE, what)
      end
      got < 0 ? Errno.__fail(-got, what) : got
    end

    def write_nonblock(text, exception: true)
      text = text.to_s unless String === text
      __may(2)
      flush
      fd = __descriptor
      raise IOError, "closed stream" if fd < 0

      got = IO.__net_send(fd, text, Socket::MSG_DONTWAIT, nil, nil)
      if got == false
        return :wait_writable if exception == false

        raise EAGAINWaitWritable, "write would block"
      end
      Errno.__fail(-got) if got < 0
      got
    end

    def sendmsg(text, flags = 0, to = nil, *controls)
      text, flags, to, controls = __message(text, flags, to, controls)
      __send_out(text, flags, to, controls, "sendmsg(2)")
    end

    def sendmsg_nonblock(text, flags = 0, to = nil, *controls, exception: true)
      text, flags, to, controls = __message(text, flags, to, controls)
      got = IO.__net_send(__fd, text, flags | Socket::MSG_DONTWAIT, to, controls)
      if got == false
        return :wait_writable if exception == false

        raise EAGAINWaitWritable, "sendmsg(2) would block"
      end
      Errno.__fail(-got, "sendmsg(2)") if got < 0
      got
    end

    def __message(text, flags, to, controls)
      __fd
      text = Errno.__str(text)
      out = nil
      unless controls.empty?
        out = "".b
        controls.each_with_index do |control, i|
          if (parts = Array.try_convert(control))
            raise ArgumentError, "an element of controls should be 3-elements array" if parts.size != 3

            level, type, data = parts
          else level, type, data = control.level, control.type, control.data
          end
          level = Socket.__level(__family, level)
          type = Socket.__message_type(__family, level, type)
          out << IO.__net_control(level, type, Errno.__str(data), i == controls.size - 1)
        end
      end
      [text, flags.nil? ? 0 : Integer.__int32(flags), to.nil? ? nil : Socket.__sockaddr(to), out]
    end

    # ---------- receiving ----------

    def recv(length, flags = nil, buffer = nil)
      got = __receive(length, flags, buffer) and got[0]
    end

    # The bytes and where they came from, or nil at the end. A symbol when it would have to wait and must not.
    def __receive(length, flags, buffer, now: false, exception: true)
      flags = flags.nil? ? 0 : Integer.__int32(flags)
      length = Integer.__int32(length)
      raise ArgumentError, "negative string size (or size too big)" if length < 0

      unless buffer.nil?
        buffer = Errno.__str(buffer)
        raise FrozenError.__new("can't modify frozen String: #{buffer.inspect}", receiver: buffer) if buffer.frozen?
      end
      raise IOError, now ? "recvfrom for buffered IO" : "recv for buffered IO" if __buffered > 0

      flags |= Socket::MSG_DONTWAIT if now
      until (got = IO.__net_receive(__fd, length, flags, 0))
        if now
          return :wait_readable if exception == false

          raise EAGAINWaitReadable, "recvfrom(2) would block"
        end
        __until(READABLE, "recvfrom(2)")
      end
      Errno.__fail(-got, "recvfrom(2)") if Integer === got
      data, from = got
      return nil if data.empty? && __type != Socket::SOCK_DGRAM

      data = buffer.replace(data.force_encoding(buffer.encoding)) if buffer
      [data, from]
    end

    def recv_nonblock(length, flags = 0, buffer = nil, exception: true)
      got = __receive(length, flags, buffer, now: true, exception: exception)
      Array === got ? got[0] : got
    end

    def read_nonblock(length, buffer = nil, exception: true)
      length = Integer.__int(length)
      raise ArgumentError, "negative string size (or size too big)" if length < 0

      unless buffer.nil?
        buffer = Errno.__str(buffer) unless String === buffer
        raise FrozenError.__new("can't modify frozen String: #{buffer.inspect}", receiver: buffer) if buffer.frozen?
      end
      fd = __descriptor
      raise IOError, "closed stream" if fd < 0

      if length == 0 || __buffered > 0 then got = super(length, buffer)
      else
        got = IO.__net_receive(fd, length, Socket::MSG_DONTWAIT, 0)
        if got == false
          return :wait_readable if exception == false

          raise EAGAINWaitReadable, "read would block"
        end
        Errno.__fail(-got) if Integer === got
        got = got[0]
        if got.empty?
          buffer&.replace("".encode(buffer.encoding))
          return nil if exception == false

          raise EOFError, "end of file reached"
        end
        got = buffer.replace(got.force_encoding(buffer.encoding)) if buffer
      end
      got
    end

    def recvmsg(length = nil, flags = 0, control_length = nil, scm_rights: false)
      __receive_message(length, flags, control_length, scm_rights, false, true)
    end

    def recvmsg_nonblock(length = nil, flags = 0, control_length = nil, scm_rights: false, exception: true)
      __receive_message(length, flags, control_length, scm_rights, true, exception)
    end

    def __receive_message(length, flags, control_length, rights, now, exception)
      most, most_control = [length, control_length].map { |n| n.nil? ? 4096 : __size(n) }
      first_flags = flags = Integer.__int32(flags) | (now ? Socket::MSG_DONTWAIT : 0)
      __fd
      raise IOError, "recvmsg for buffered IO" if __buffered > 0

      # What does not fit is looked at first, with more room each time.
      grow = (length.nil? || control_length.nil?) && __type != Socket::SOCK_STREAM
      collected = false
      while true
        flags |= Socket::MSG_PEEK if grow
        got = IO.__net_receive(__fd, most, flags, most_control)
        if got == false
          unless now
            __until(READABLE, "recvmsg(2)")
            next
          end
          return :wait_readable if exception == false

          raise EAGAINWaitReadable, "recvmsg(2) would block"
        end
        if Integer === got
          if !collected && [Errno::EMFILE::Errno, Errno::EMSGSIZE::Errno].include?(-got)
            GC.start
            collected = true
            next
          end
          Errno.__fail(-got, "recvmsg(2)")
        end
        data, from, controls, said = got
        return nil if data.empty? && __type != Socket::SOCK_DGRAM
        break unless grow

        grown = false
        if length.nil? && data.bytesize == most
          most *= 2
          grown = true
        end
        if control_length.nil? && said & Socket::MSG_CTRUNC != 0
          most_control *= 2
          grown = true
        end
        unless grown
          grow = false
          break if flags == first_flags

          grown = true
          flags = first_flags
        end
        __give_up(controls)
      end
      result = [data, __address(from), said]
      IO.__net_controls(controls).each do |level, type, bytes|
        raise TypeError, "invalid control message (cmsg_len == 0)" if bytes.nil?

        control = Socket::AncillaryData.__new(__family, level, type, bytes)
        if level == Socket::SOL_SOCKET && type == Socket::SCM_RIGHTS
          files = bytes.unpack("i*")
          rights ? control.__take(files) : files.each { |file| Process.__close(file) }
        end
        result << control
      end
      result
    end

    def __size(number)
      number = Integer.__int(number)
      raise RangeError, "integer #{number} too small to convert to `unsigned long'" if number < -(1 << 63)
      raise ArgumentError, "negative string size (or size too big)" if number < 0

      number
    end

    # Descriptors that came with a message nobody gets are closed.
    def __give_up(controls)
      IO.__net_controls(controls).each do |level, type, bytes|
        next unless bytes && level == Socket::SOL_SOCKET && type == Socket::SCM_RIGHTS

        bytes.unpack("i*").each { |file| Process.__close(file) }
      end
    end

    # ---------- servers ----------

    def __listen(backlog)
      backlog = Integer.__int32(backlog)
      got = IO.__net_call(2, __fd, backlog, 0, nil)
      got < 0 ? Errno.__fail(-got, "listen(2)") : 0
    end

    # A connection as descriptor and address.
    def __accept
      collected = false
      while true
        got = IO.__net_accept(__fd)
        return got if Array === got

        if got == false then __until(READABLE, "accept(2)")
        elsif !collected && [Errno::EMFILE::Errno, Errno::ENFILE::Errno, Errno::ENOMEM::Errno].include?(-got)
          GC.start
          collected = true
        else Errno.__fail(-got, "accept(2)")
        end
      end
    end

    def __accept_now(exception)
      got = IO.__net_accept(__fd)
      return got if Array === got

      error = got ? -got : Errno::EAGAIN::Errno
      unless [Errno::EAGAIN::Errno, Errno::ECONNABORTED::Errno, Errno::EPROTO::Errno].include?(error)
        Errno.__fail(error, "accept(2)")
      end
      return :wait_readable if exception == false
      raise EAGAINWaitReadable, "accept(2) would block" if error == Errno::EAGAIN::Errno

      raise Errno.__class(error).new("accept(2) would block").extend(IO::WaitReadable)
    end

    undef_method :initialize
  end

  class Socket < BasicSocket
    class ResolutionError < SocketError
      def error_code = @__code
      def __coded(code)
        @__code = code
        self
      end
    end

    module Constants; end
    @sizes = IO.__constants(5).to_h
    @table = {}
    IO.__constants(2).each do |name, value|
      @table[name.name] = value
      const_set(name, value)
      Constants.const_set(name, value)
    end

    # What may be given by name: which constants, what may be left off, and what a wrong one is called.
    KINDS__ = {
      family: [/\A[AP]F_/, /\AAF_/, "unknown socket domain"], type: [/\ASOCK_/, /\ASOCK_/, "unknown socket type"],
      protocol: [/\AIPPROTO_/, /\AIPPROTO_/, "unknown IP protocol"],
      level: [/\ASOL_SOCKET\z/, /\ASOL_/, "unknown protocol level"],
      ip_level: [/\A(?:SOL_SOCKET\z|IPPROTO_)/, /\A(?:SOL_|IPPROTO_)/, "unknown protocol level"],
      so: [/\ASO_/, /\ASO_/, "unknown socket level option name"], ip: [/\AIP_/, /\AIP_/, "unknown IP level option name"],
      ipv6: [/\AIPV6_/, /\AIPV6_/, "unknown IPv6 level option name"], tcp: [/\ATCP_/, /\ATCP_/, "unknown TCP level option name"],
      udp: [/\AUDP_/, /\AUDP_/, "unknown UDP level option name"], shut: [/\ASHUT_/, /\ASHUT_/, "unknown shutdown argument"],
      scm: [/\ASCM_/, /\ASCM_/, "unknown UNIX control message"], local: [/\ALOCAL_/, /\ALOCAL_/, ""],
      # Only for showing them.
      af: [/\AAF_/, nil, ""], pf: [/\APF_/, nil, ""]
    }.freeze
    @named = {}
    @shown = {}

    class << self
      def __size(name) = @sizes[name]

      # A constant's value from its name or number.
      def __number(kind, given, wrong = nil)
        return Integer.__int32(given) if Integer === given

        text = Symbol === given ? given.name : String.try_convert(given)
        return Integer.__int32(given) if text.nil?

        __value(kind, text) || raise(SocketError, "#{wrong || KINDS__[kind][2]}: #{text[/\A[^\0]*/m]}")
      end

      def __value(kind, text)
        names = @named[kind] ||= begin
          which, optional = KINDS__[kind]
          found = @table.select { |name, _| which.match?(name) }
          found.to_a.each { |name, value| found[name.sub(optional, "")] ||= value if optional&.match?(name) }
          found
        end
        names[text]
      end

      # The first name for a value, as it is or without what may be left off.
      def __name(kind, value, short: false)
        names = @shown[[kind, short]] ||= begin
          which, optional = KINDS__[kind]
          @table.each_with_object({}) do |(name, number), all|
            next unless which.match?(name)

            all[number] ||= (short ? name.sub(optional, "") : name).dup.force_encoding("US-ASCII").freeze
          end
        end
        names[value]
      end

      def __ip?(family) = family == AF_INET || family == AF_INET6
      def __level(family, given) = __number(__ip?(family) ? :ip_level : :level, given)

      def __option_kind(family, level)
        return :so if level == SOL_SOCKET
        return nil unless family == AF_INET || family == AF_INET6

        case level
        when IPPROTO_IP then :ip
        when IPPROTO_IPV6 then :ipv6
        when IPPROTO_TCP then :tcp
        when IPPROTO_UDP then :udp
        end
      end

      def __option(family, level, given)
        kind = __option_kind(family, level)
        kind ? __number(kind, given) : Integer.__int32(given)
      end

      def __message_type(family, level, given)
        kind = level == SOL_SOCKET ? :scm : __option_kind(family, level)
        return Integer.__int32(given) unless kind

        __number(kind, given, "unknown #{{ scm: "UNIX", ip: "IP", ipv6: "IPv6", tcp: "TCP", udp: "UDP" }[kind]} control message")
      end

      # The bytes of an address given as an Addrinfo or a string.
      def __sockaddr(given) = Addrinfo === given ? given.to_sockaddr : Errno.__str(given)

      # A text in an error, inspected when it cannot be printed.
      def __plain(text)
        text = text.to_s
        text.valid_encoding? && text.match?(/\A[[:print:]]*\z/) ? text : text.inspect
      end

      def __fail_for(error, what, host, port)
        message = "#{what} for #{host.inspect} port #{__plain(port)}"
        raise IO::TimeoutError, message if error == Errno::ETIMEDOUT::Errno

        Errno.__fail(error, message)
      end

      def __fail_at(error, what, address)
        address = Addrinfo.__made(address, 0, 0, 0) unless Addrinfo === address
        Errno.__fail(error, "#{what} for #{address.inspect_sockaddr}")
      end

      # ---------- lookups ----------

      def __fail_lookup(what, code, error)
        Errno.__fail(error, what) if code == EAI_SYSTEM && error != 0

        raise ResolutionError.__new("#{what}: #{IO.__net_says(code, false)}").__coded(code)
      end

      # A host as text, and whether it is a number for sure.
      def __host(host)
        return [nil, false] if host.nil?
        return [IO.__net_show([Process.__unsigned(host)].pack("N")), true] if Integer === host

        host = Process.__text(host)
        return ["0.0.0.0", true] if host.empty? || host == "<any>"
        return ["255.255.255.255", true] if host == "<broadcast>"
        raise ArgumentError, "hostname too long (#{host.bytesize})" if host.bytesize >= 1025

        [host, false]
      end

      # All that a host and a service stand for: [family, type, protocol, address, canonical name] of each.
      def __look(host, port, family = 0, type = 0, protocol = 0, flags = 0, guess: true)
        name, number = __host(host)
        flags |= AI_NUMERICHOST if number
        if port.nil? then service = nil
        elsif Integer === port
          service = Integer.__int(port).to_s
          flags |= AI_NUMERICSERV
        else
          service = Process.__text(port)
          raise ArgumentError, "service name too long (#{service.bytesize})" if service.bytesize >= 32
        end
        type = SOCK_DGRAM if guess && type == 0 && service&.match?(/\A\s*[-+]?\d+\z/)
        found = __numeric(name, service, family, type, protocol)
        return found if found

        if name && flags & AI_NUMERICHOST == 0 && (scheduler = Fiber.current_scheduler) && scheduler.respond_to?(:address_resolve, true)
          numbers = scheduler.__send__(:address_resolve, host) || []
          found = numbers.flat_map { |one| __numeric(__host(one)[0], service, family, type, protocol) || [] }
          __fail_lookup("getaddrinfo", EAI_NONAME, 0) if found.empty?
          return found
        end
        found = IO.__net_look(name, service, family, type, protocol, flags, flags & AI_NUMERICHOST != 0 && flags & AI_NUMERICSERV != 0)
        return found unless Integer === found[0]

        raise SocketError, "newline at the end of hostname" if name&.end_with?("\n")

        __fail_lookup("getaddrinfo", *found)
      end

      # The same for an address and a port that are numbers, without asking the system.
      def __numeric(name, service, family, type, protocol)
        return nil if name.nil? || (service && (!service.match?(/\A\d*\z/) || service.to_i > 0xffff))
        return nil unless (bytes = IO.__net_number(name))

        its = bytes.bytesize == 4 ? PF_INET : PF_INET6
        return nil unless family == 0 || family == its

        address = IO.__net_ip(bytes, service.to_i, 0)
        found = [[SOCK_STREAM, IPPROTO_TCP], [SOCK_DGRAM, IPPROTO_UDP], [SOCK_RAW, 0]].filter_map do |kind, by|
          next unless (type == 0 || type == kind) && (protocol == 0 || by == 0 || protocol == by)

          [its, kind, protocol == 0 ? by : protocol, address.dup, nil]
        end
        found.empty? ? nil : found
      end

      # Host and service of an address, or an error.
      def __text_of(address, flags)
        numeric = NI_NUMERICHOST | NI_NUMERICSERV
        got = IO.__net_text(address, flags, flags & numeric == numeric)
        Integer === got[0] ? __fail_lookup("getnameinfo", *got) : got
      end

      # The answer to `reverse_lookup`: whether to look the name up.
      def __reverse(given, usual)
        case given
        when nil then usual
        when true, false then given
        when :hostname then true
        when :numeric then false
        when Symbol then raise ArgumentError, "invalid reverse_lookup flag: :#{given}"
        else raise TypeError, "wrong argument type #{Errno.__type(given)} (expected Symbol)"
        end
      end

      # [family, port, host, number], as addr and peeraddr give it.
      def __ip_address(address, lookup)
        family = IO.__net_parts(address)[0]
        name = nil
        if lookup
          got = IO.__net_text(address, 0, false)
          name = got[0] unless Integer === got[0]
        end
        number, port = __text_of(address, NI_NUMERICHOST | NI_NUMERICSERV)
        [__name(:af, family)&.dup || "unknown:#{family}", port.to_i, name || number, number]
      end

      def __unix_path(address)
        start = __size(:PATH_AT)
        address.bytesize <= start ? "".b : address.byteslice(start..).sub(/\0+\z/n, "")
      end

      # ---------- connecting ----------

      def __open(domain, type, protocol)
        got = IO.__net_new(domain, type, protocol)
        if got < 0 && [Errno::EMFILE::Errno, Errno::ENFILE::Errno, Errno::ENOMEM::Errno].include?(-got)
          GC.start
          got = IO.__net_new(domain, type, protocol)
        end
        got
      end

      # Connect a descriptor, waiting for it. Gives 0 or the error's number.
      def __connect(number, address, timeout = nil)
        got = IO.__net_call(1, number, 0, 0, address)
        return 0 if got == 0
        return -got unless got == false || got == -Errno::EINPROGRESS::Errno

        error = __pending(number)
        gone = [Errno::EALREADY::Errno, Errno::EISCONN::Errno, Errno::ECONNREFUSED::Errno, Errno::EHOSTUNREACH::Errno]
        return error if gone.include?(error)

        ready = if (scheduler = Fiber.current_scheduler)
                  scheduler.io_wait(IO.for_fd(number, autoclose: false), IO::READABLE | IO::WRITABLE, timeout)
                else IO.__poll([number, 5], IO.__interval(timeout))[0] != 0
                end
        error = __pending(number)
        return Errno::ETIMEDOUT::Errno if error == 0 && timeout && !ready

        going = [0, Errno::EINTR::Errno, Errno::EAGAIN::Errno, Errno::EINPROGRESS::Errno, Errno::EALREADY::Errno, Errno::EISCONN::Errno]
        going.include?(error) ? 0 : error
      end

      def __pending(number)
        got = IO.__net_option(number, SOL_SOCKET, SO_ERROR)
        Integer === got ? -got : got.unpack1("i")
      end

      # A TCP socket that is connected, or that listens: its descriptor.
      def __tcp(host, port, local_host, local_port, server: false, timeout: nil)
        IO.__interval(timeout)
        remotes = __look(host, port, 0, SOCK_STREAM, 0, server ? AI_PASSIVE : 0)
        locals = __look(local_host, local_port, 0, SOCK_STREAM) if !server && !(local_host.nil? && local_port.nil?)
        error = 0
        what = nil
        by_local = false
        remotes.each do |family, type, protocol, address|
          next unless __ip?(family)

          local = locals&.find { |one| one[0] == family }
          next if locals && !local

          number = __open(family, type, protocol)
          what = "socket(2)"
          if number < 0
            error = -number
            next
          end
          done = false
          begin
            by_local = false
            if server
              IO.__net_call(4, number, SOL_SOCKET, SO_REUSEADDR, [1].pack("i"))
              error = IO.__net_call(0, number, 0, 0, address).abs
              what = "bind(2)"
            else
              if local
                IO.__net_call(4, number, SOL_SOCKET, SO_REUSEADDR, [1].pack("i"))
                error = IO.__net_call(0, number, 0, 0, local[3]).abs
                by_local = error != 0
                what = "bind(2)"
              end
              if error == 0 || !by_local
                error = __connect(number, address, timeout)
                what = "connect(2)"
              end
            end
            if error == 0 && server
              error = IO.__net_call(2, number, SOMAXCONN, 0, nil).abs
              Errno.__fail(error, "listen(2)") if error != 0
            end
            done = error == 0
            return number if done
          ensure
            Process.__close(number) unless done
          end
        end
        by_local ? __fail_for(error, what, local_host, local_port) : __fail_for(error, what, host, port)
      end

      # ---------- what a program calls ----------

      def socketpair(domain, type = nil, protocol = nil, &block)
        __pair(self, __number(:family, domain), __number(:type, type.nil? ? SOCK_STREAM : type), protocol, block)
      end

      def __pair(kind, domain, type, protocol, block)
        got = IO.__net_pair(domain, type, protocol.nil? ? 0 : Integer.__int32(protocol))
        Errno.__fail(-got, "socketpair(2)") if Integer === got
        pair = got.map { |number| kind.allocate.__adopt(number) }
        return pair unless block

        begin
          block.call(pair)
        ensure
          pair.each do |one|
            one.close
          rescue StandardError
            nil
          end
        end
      end
      alias pair socketpair

      def gethostname
        got = IO.__net_host
        Integer === got ? Errno.__fail(-got, "gethostname(3)") : got
      end

      def gethostbyname(host)
        __rb_warn("Socket.gethostbyname is deprecated; use Addrinfo.getaddrinfo instead.")
        __hostent(host) do |address|
          family, _, bytes = IO.__net_parts(address)
          raise SocketError, "unknown socket family:#{family}" if bytes.empty?

          bytes
        end
      end

      def __hostent(host)
        found = __look(host, nil, 0, SOCK_STREAM, 0, AI_CANONNAME)
        name = found[0][4]
        aliases = name && Array === (got = IO.__net_host_of(name, 0)) ? got[2] : []
        [name || __host(host)[0].b, aliases, found[0][0], *found.map { |one| yield one[3] }]
      end

      def gethostbyaddr(address, family = nil)
        __rb_warn("Socket.gethostbyaddr is deprecated; use Addrinfo#getnameinfo instead.")
        address = Errno.__str(address)
        family = family.nil? ? (address.bytesize == 16 ? AF_INET6 : AF_INET) : __number(:family, family)
        got = IO.__net_host_of(address, family)
        raise SocketError, IO.__net_says(got, true) if Integer === got

        [got[1], got[2], got[0], *got[3]]
      end

      def getservbyname(service, protocol = nil)
        service = Process.__text(service)
        protocol = protocol.nil? ? "tcp" : Process.__text(protocol)
        IO.__net_service(service, protocol) || begin
          raise SocketError, "no such service #{service}/#{protocol}" unless service.match?(/\A\s*[-+]?(?:0[xX]\h+|\d+)\z/)

          service.lstrip.match?(/\A[-+]?0/) ? service.oct : service.to_i
        end
      end

      def getservbyport(port, protocol = nil)
        port = Integer.__int(port)
        raise RangeError, "integer #{port} too #{port > 0 ? "big" : "small"} to convert into `int16_t'" unless port.between?(0, 0xffff)

        protocol = protocol.nil? ? "tcp" : Process.__text(protocol)
        IO.__net_service(port, protocol) || raise(SocketError, "no such service for port #{port}/#{protocol}")
      end

      def getaddrinfo(host, port, family = nil, type = nil, protocol = nil, flags = nil, reverse_lookup = nil)
        family = family.nil? ? 0 : __number(:family, family)
        type = type.nil? ? 0 : __number(:type, type)
        lookup = __reverse(reverse_lookup, BasicSocket.__lookup)
        __look(host, port, family, type, protocol.nil? ? 0 : Integer.__int32(protocol), flags.nil? ? 0 : Integer.__int32(flags), guess: false).map do |found|
          address = __ip_address(found[3], lookup)
          address[2] = found[4] if found[4]
          address.push(*found.first(3))
        end
      end

      def getnameinfo(address, flags = nil)
        flags = flags.nil? ? 0 : Integer.__int32(flags)
        if Addrinfo === address || (text = String.try_convert(address))
          text ||= address.to_sockaddr
          raise TypeError, "sockaddr length too big" if text.bytesize > __size(:ADDRESS)

          return __text_of(text, flags)
        end
        parts = Array.try_convert(address) or raise TypeError, "expecting String or Array"
        family, port, host = parts
        raise ArgumentError, "array size should be 3 or 4, #{parts.size} given" if parts.size < 3

        look_flags = 0
        if parts.size >= 4 && !parts[3].nil?
          host = parts[3]
          look_flags = AI_NUMERICHOST
        end
        found = __look(host, port, family.nil? ? 0 : __number(:family, family), flags & NI_DGRAM != 0 ? SOCK_DGRAM : SOCK_STREAM, 0, look_flags, guess: false)
        names = found.map { |one| __text_of(one[3], flags) }
        raise SocketError, "sockaddr resolved to multiple nodename" if names.uniq.size > 1

        names[0]
      end

      def pack_sockaddr_in(port, host) = __look(host, port)[0][3]
      alias sockaddr_in pack_sockaddr_in

      def unpack_sockaddr_in(address)
        address = __sockaddr(address)
        raise ArgumentError, "too short sockaddr" if address.bytesize < 2

        family, port = IO.__net_parts(address)
        raise ArgumentError, "not an AF_INET/AF_INET6 sockaddr" unless __ip?(family)

        [port, __text_of(address, NI_NUMERICHOST | NI_NUMERICSERV)[0]]
      end

      def __pack_path(path)
        IO.__net_unix(path) || raise(ArgumentError, "too long unix socket path (#{path.bytesize} bytes given but #{__size(:PATH)} bytes max)")
      end

      def pack_sockaddr_un(path) = __pack_path(Errno.__str(path))
      alias sockaddr_un pack_sockaddr_un

      def unpack_sockaddr_un(address)
        address = __sockaddr(address)
        raise ArgumentError, "too short sockaddr" if address.bytesize < 2
        raise ArgumentError, "not an AF_UNIX sockaddr" if IO.__net_parts(address)[0] != AF_UNIX
        raise TypeError, "too long sockaddr_un - #{address.bytesize} longer than #{__size(:UNIX)}" if address.bytesize > __size(:UNIX)

        __unix_path(address)
      end

      def getifaddrs
        got = IO.__net_interfaces
        Errno.__fail(-got, "getifaddrs") if Integer === got
        got.each_slice(6).map { |parts| Ifaddr.__made(parts) }
      end

      def ip_address_list
        got = IO.__net_interfaces
        Errno.__fail(-got, "getifaddrs") if Integer === got
        got.each_slice(6).filter_map do |_, _, address,|
          family = IO.__net_parts(address)[0]
          Addrinfo.__made(address, family, 0, 0) if __ip?(family)
        end
      end
    end

    def initialize(domain, type, protocol = nil)
      domain = Socket.__number(:family, domain)
      type = Socket.__number(:type, type)
      got = Socket.__open(domain, type, protocol.nil? ? 0 : Integer.__int32(protocol))
      Errno.__fail(-got, "socket(2)") if got < 0
      __adopt(got)
    end

    def connect(address)
      bytes = Socket.__sockaddr(address)
      error = Socket.__connect(__fd, bytes)
      error == 0 ? 0 : Socket.__fail_at(error, "connect(2)", Addrinfo === address ? address : bytes)
    end

    def connect_nonblock(address, exception: true)
      bytes = Socket.__sockaddr(address)
      got = IO.__net_call(1, __fd, 0, 0, bytes)
      return 0 if got == 0

      error = got ? -got : Errno::EAGAIN::Errno
      if error == Errno::EINPROGRESS::Errno
        return :wait_writable if exception == false

        raise IO::EINPROGRESSWaitWritable, "connect(2) would block"
      end
      return 0 if error == Errno::EISCONN::Errno && exception == false

      Socket.__fail_at(error, "connect(2)", Addrinfo === address ? address : bytes)
    end

    def bind(address)
      bytes = Socket.__sockaddr(address)
      got = IO.__net_call(0, __fd, 0, 0, bytes)
      got == 0 ? 0 : Socket.__fail_at(-got, "bind(2)", Addrinfo === address ? address : bytes)
    end

    def listen(backlog) = __listen(backlog)

    def accept
      number, from = __accept
      peer = Socket.__alloc.__adopt(number)
      [peer, peer.__address(from)]
    end

    def accept_nonblock(exception: true)
      got = __accept_now(exception)
      return got if Symbol === got

      peer = Socket.__alloc.__adopt(got[0])
      [peer, peer.__address(got[1])]
    end

    def sysaccept
      number, from = __accept
      type = IO.__net_option(number, SOL_SOCKET, SO_TYPE).unpack1("i")
      [number, Addrinfo.__made(from, IO.__net_parts(from)[0], type, 0)]
    end

    def recvfrom(length, flags = nil, buffer = nil)
      data, from = __receive(length, flags, buffer)
      data && [data, __address(from)]
    end

    def recvfrom_nonblock(length, flags = 0, buffer = nil, exception: true)
      got = __receive(length, flags, buffer, now: true, exception: exception)
      Array === got ? [got[0], __address(got[1])] : got
    end
  end

  class IPSocket < BasicSocket
    def self.getaddress(host) = Socket.__text_of(Socket.__look(host, nil, 0, Socket::SOCK_STREAM)[0][3], Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV)[0]

    def addr(reverse_lookup = nil)
      __fd
      Socket.__ip_address(__name_of(false), Socket.__reverse(reverse_lookup, @__lookup))
    end

    def peeraddr(reverse_lookup = nil)
      __fd
      Socket.__ip_address(__name_of(true), Socket.__reverse(reverse_lookup, @__lookup))
    end

    def recvfrom(length, flags = nil, buffer = nil) = __from_ip(__receive(length, flags, buffer))

    def __from_ip(got)
      return got unless Array === got

      [got[0], got[1].empty? ? nil : Socket.__ip_address(got[1], @__lookup)]
    end

    def inspect
      text = super
      number = __descriptor
      return text if number < 0 || Integer === (name = IO.__net_name(number, false))

      family = Socket.__name(:af, IO.__net_parts(name)[0]) or return text
      host, port = IO.__net_text(name, Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV, true)
      "#{text.delete_suffix(">")}, #{family}#{", #{host}, #{port}" unless Integer === host}>"
    rescue IOError
      text
    end

    undef_method :getpeereid
  end

  class TCPSocket < IPSocket
    def self.gethostbyname(host)
      __rb_warn("TCPSocket.gethostbyname is deprecated; use Addrinfo.getaddrinfo instead.")
      Socket.__hostent(host) { |address| Socket.__text_of(address, Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV)[0] }
    end

    def initialize(host, port, local_host = nil, local_port = nil, resolv_timeout: nil, connect_timeout: nil)
      __adopt(Socket.__tcp(host, port, local_host, local_port, timeout: connect_timeout))
    end
  end

  class TCPServer < TCPSocket
    def initialize(host = (one = true; nil), port)
      __adopt(Socket.__tcp(host, port, nil, nil, server: true))
    end

    def accept = TCPSocket.__alloc.__adopt(__accept[0])
    def sysaccept = __accept[0]
    def listen(backlog) = __listen(backlog)

    def accept_nonblock(exception: true)
      got = __accept_now(exception)
      Symbol === got ? got : TCPSocket.__alloc.__adopt(got[0])
    end
  end

  class UDPSocket < IPSocket
    def initialize(family = (none = true; nil))
      family = none ? Socket::AF_INET : Socket.__number(:family, family)
      got = Socket.__open(family, Socket::SOCK_DGRAM, 0)
      Errno.__fail(-got, "socket(2) - udp") if got < 0
      __adopt(got)
    end

    def connect(host, port)
      __each_of(host, port, "connect(2)") { |address| Socket.__connect(__fd, address) }
      0
    end

    def bind(host, port)
      __each_of(host, port, "bind(2)") { |address| -IO.__net_call(0, __fd, 0, 0, address) }
      0
    end

    # The first address the block takes: it gives 0, or below 0 what it is worth, or an error's number.
    def __each_of(host, port, what)
      error = 0
      __fd
      Socket.__look(host, port, __family, Socket::SOCK_DGRAM).each do |found|
        error = yield found[3]
        return -error if error <= 0
      end
      Socket.__fail_for(error, what, host, port)
    end

    def send(text, flags, host = nil, port = (none = true; nil))
      return super(text, flags, host) if none

      text = Errno.__str(text)
      flags = Integer.__int32(flags)
      __each_of(host, port, "sendto(2)") do |address|
        until (got = IO.__net_send(__fd, text, flags, address, nil))
          __until(IO::WRITABLE, "sendto(2)")
        end
        -got
      end
    end

    def recvfrom_nonblock(length, flags = 0, buffer = nil, exception: true)
      __from_ip(__receive(length, flags, buffer, now: true, exception: exception))
    end
  end

  class UNIXSocket < BasicSocket
    class << self
      def socketpair(type = Socket::SOCK_STREAM, protocol = nil, &block)
        Socket.__pair(self, Socket::AF_UNIX, Socket.__number(:type, type), protocol, block)
      end
      alias pair socketpair
    end

    def initialize(path) = __adopt(__unix(path, false))

    def __unix(path, server)
      path = path.to_path if !(String === path) && path.respond_to?(:to_path)
      path = Errno.__str(path)
      # A name that starts with NUL is one of Linux's own.
      path = File.path(path) unless path.start_with?("\0")
      if path.bytesize > Socket.__size(:PATH)
        raise ArgumentError, "too long unix socket path (#{path.bytesize}bytes given but #{Socket.__size(:PATH)}bytes max)"
      end
      address = IO.__net_unix(path)
      about = Socket.__plain(path)
      number = Socket.__open(Socket::AF_UNIX, Socket::SOCK_STREAM, 0)
      Errno.__fail(-number, "socket(2) for #{about}") if number < 0
      begin
        error = server ? -IO.__net_call(0, number, 0, 0, address) : Socket.__connect(number, address)
        Errno.__fail(error, "connect(2) for #{about}") if error != 0
        if server
          got = IO.__net_call(2, number, Socket::SOMAXCONN, 0, nil)
          Errno.__fail(-got, "listen(2) for #{about}") if got < 0
          @__path = path.dup.freeze
        end
        done = true
        number
      ensure
        Process.__close(number) unless done
      end
    end

    def path
      __fd
      (@__path ||= Socket.__unix_path(__name_of(false)).freeze).dup
    end

    def addr = ["AF_UNIX", Socket.__unix_path(__name_of(false))]
    def peeraddr = ["AF_UNIX", Socket.__unix_path(__name_of(true))]

    def recvfrom(length, flags = nil, buffer = nil)
      data, from = __receive(length, flags, buffer)
      data && [data, ["AF_UNIX", Socket.__unix_path(from)]]
    end

    def send_io(io)
      number = case io
               when IO then io.fileno
               when Integer then Integer.__int32(io)
               else raise TypeError, "neither IO nor file descriptor"
               end
      control = IO.__net_control(Socket::SOL_SOCKET, Socket::SCM_RIGHTS, [number].pack("i"), true)
      __send_out("\0", 0, nil, control, __about("sendmsg(2)"))
      nil
    end

    def recv_io(type = IO, mode = nil)
      collected = false
      begin
        until (got = IO.__net_receive(__fd, 1, 0, 24))
          __until(IO::READABLE, __about("recvmsg(2)"))
        end
        Errno.__fail(-got, __about("recvmsg(2)")) if Integer === got
        controls = IO.__net_controls(got[2])
        # Descriptors may have run out. That gets one more try.
        again = controls.empty? && !collected
        GC.start if again
        collected = true
      end while again
      if controls.empty?
        raise SocketError, "file descriptor was not passed (msg_controllen=#{got[2].bytesize} smaller than sizeof(struct cmsghdr)=16)"
      end
      level, kind, data = controls[0]
      raise SocketError, "file descriptor was not passed (cmsg_level=#{level}, #{Socket::SOL_SOCKET} expected)" if level != Socket::SOL_SOCKET
      raise SocketError, "file descriptor was not passed (cmsg_type=#{kind}, #{Socket::SCM_RIGHTS} expected)" if kind != Socket::SCM_RIGHTS

      files = data.unpack("i*")
      if files.size != 1
        files.each { |file| Process.__close(file) }
        raise SocketError, "file descriptor was not passed (cmsg_len=#{16 + data.bytesize}, 20 expected)"
      end
      return files[0] if type.nil?

      mode.nil? ? type.for_fd(files[0]) : type.for_fd(files[0], mode)
    end
  end

  class UNIXServer < UNIXSocket
    def initialize(path) = __adopt(__unix(path, true))
    def accept = UNIXSocket.__alloc.__adopt(__accept[0])
    def sysaccept = __accept[0]
    def listen(backlog) = __listen(backlog)

    def accept_nonblock(exception: true)
      got = __accept_now(exception)
      Symbol === got ? got : UNIXSocket.__alloc.__adopt(got[0])
    end
  end

  # ---------- addresses ----------

  class Addrinfo
    class << self
      def __made(address, pfamily, type, protocol, canonical = nil, shown = nil)
        raise ArgumentError, "sockaddr string too big" if address.bytesize > Socket.__size(:ADDRESS)

        __alloc.__set(address.b, pfamily, type, protocol, canonical, shown)
      end

      # What was asked for, as far as it does not show in the address itself.
      def __asked(host, service, address)
        names = IO.__net_text(address, Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV, true)
        unless Integer === names[0]
          host = nil if String === host && host[/\A[^\0]*/m].b == names[0]
          service = nil if String === service ? service[/\A[^\0]*/m].b == names[1] : Integer === service && service == names[1].to_i
        end
        shown = String === host ? +host.to_s : nil
        if String === service then shown = "#{shown}:#{service}"
        elsif Integer === service && service != 0 then shown = "#{shown}:#{service}"
        end
        shown&.freeze
      end

      def getaddrinfo(host, service, family = nil, type = nil, protocol = nil, flags = nil, timeout: nil)
        family = family.nil? ? 0 : Socket.__number(:family, family)
        type = type.nil? ? 0 : Socket.__number(:type, type)
        found = Socket.__look(host, service, family, type, protocol.nil? ? 0 : Integer.__int32(protocol), flags.nil? ? 0 : Integer.__int32(flags), guess: false)
        shown = __asked(host, service, found[0][3])
        found.map { |its, kind, by, address, canonical| __made(address, its, kind, by, canonical&.freeze, shown) }
      end

      def __first(host, service, type, protocol)
        its, kind, by, address, canonical = Socket.__look(host, service, 0, type, protocol, guess: false)[0]
        __made(address, its, kind, by, canonical&.freeze, __asked(host, service, address))
      end

      def ip(host) = __first(host, nil, 0, 0).__plain_ip
      def tcp(host, port) = __first(host, port, Socket::SOCK_STREAM, Socket::IPPROTO_TCP)
      def udp(host, port) = __first(host, port, Socket::SOCK_DGRAM, Socket::IPPROTO_UDP)

      def unix(path, type = nil)
        type = type.nil? ? Socket::SOCK_STREAM : Socket.__number(:type, type)
        __made(Socket.__pack_path(Errno.__str(path)), Socket::PF_UNIX, type, 0)
      end
    end

    def __set(address, pfamily, type, protocol, canonical, shown)
      @__address = address
      @__pfamily = pfamily
      @__type = type
      @__protocol = protocol
      @__canonical = canonical
      @__shown = shown
      self
    end

    def __plain_ip
      @__type = @__protocol = 0
      self
    end

    def __address = @__address || raise(TypeError, "uninitialized socket address")
    def __shown = @__shown

    def initialize(address, family = nil, type = nil, protocol = nil)
      raise TypeError, "already initialized socket address" if @__address

      family = family.nil? ? 0 : Socket.__number(:family, family)
      type = type.nil? ? 0 : Socket.__number(:type, type)
      protocol = protocol.nil? ? 0 : Integer.__int32(protocol)
      unless (parts = Array.try_convert(address))
        address = Errno.__str(address)
        raise ArgumentError, "sockaddr string too big" if address.bytesize > Socket.__size(:ADDRESS)

        return __set(address.b, family, type, protocol, nil, nil)
      end
      name = Errno.__str(parts[0])
      its = Socket.__value(:family, name) or raise SocketError, "unknown address family: #{Process.__text(name)}"
      case its
      when Socket::AF_INET, Socket::AF_INET6
        service = Integer.__int32(parts[1])
        host = parts[2]
        host = Errno.__str(host) unless host.nil?
        number = Errno.__str(parts[3])
        family = its if family == 0
        found = Socket.__look(number, service, family, type, protocol, Socket::AI_NUMERICHOST | Socket::AI_NUMERICSERV)[0]
        __set(found[3], family, type, protocol, found[4]&.freeze, number == host ? nil : Addrinfo.__asked(host, service, found[3]))
      when Socket::AF_UNIX
        __set(Socket.__pack_path(Errno.__str(parts[1])), Socket::PF_UNIX, Socket::SOCK_STREAM, 0, nil, nil)
      else raise SocketError, "unexpected address family"
      end
    end

    def afamily = IO.__net_parts(__address)[0]
    def pfamily = __address && @__pfamily
    def socktype = __address && @__type
    def protocol = __address && @__protocol
    def canonname = __address && @__canonical
    def to_sockaddr = __address.dup
    alias to_s to_sockaddr
    def ip? = Socket.__ip?(afamily)
    def ipv4? = afamily == Socket::AF_INET
    def ipv6? = afamily == Socket::AF_INET6
    def unix? = afamily == Socket::AF_UNIX

    def getnameinfo(flags = nil)
      flags = flags.nil? ? 0 : Integer.__int32(flags)
      flags |= Socket::NI_DGRAM if socktype == Socket::SOCK_DGRAM
      Socket.__text_of(__address, flags)
    end

    def ip_unpack
      raise SocketError, "need IPv4 or IPv6 address" unless ip?

      host, port = getnameinfo(Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV)
      [host, port.to_i]
    end

    def ip_address = ip_unpack[0]

    def ip_port
      raise SocketError, "need IPv4 or IPv6 address" unless ip?
      raise SocketError, "unexpected sockaddr size for IPv4" if ipv4? && __address.bytesize != Socket.__size(:IN)
      raise SocketError, "unexpected sockaddr size for IPv6" if ipv6? && __address.bytesize != Socket.__size(:IN6)

      IO.__net_parts(__address)[1]
    end

    def unix_path
      raise SocketError, "need AF_UNIX address" unless unix?

      start = Socket.__size(:PATH_AT)
      raise SocketError, "too short AF_UNIX address: #{__address.bytesize} bytes given for minimum #{start} bytes." if __address.bytesize < start

      path = Socket.__unix_path(__address)
      return path if path.bytesize <= Socket.__size(:PATH)

      raise SocketError, "too long AF_UNIX path (#{path.bytesize} bytes given but #{Socket.__size(:PATH)} bytes max)"
    end

    # ---------- kinds of addresses ----------

    def __v4 = ipv4? ? IO.__net_parts(__address)[2].unpack1("N") : nil
    def __v6 = ipv6? ? IO.__net_parts(__address)[2] : nil
    def ipv4_private? = !(a = __v4).nil? && (a >> 24 == 10 || a >> 20 == 0xac1 || a >> 16 == 0xc0a8)
    def ipv4_loopback? = !(a = __v4).nil? && a >> 24 == 127
    def ipv4_multicast? = !(a = __v4).nil? && a >> 28 == 14
    def ipv6_unspecified? = __v6 == "\0".b * 16
    def ipv6_loopback? = __v6 == "\0".b * 15 + "\1".b
    def ipv6_multicast? = __v6&.getbyte(0) == 255
    def ipv6_linklocal? = !(a = __v6).nil? && a.getbyte(0) == 0xfe && a.getbyte(1) & 0xc0 == 0x80
    def ipv6_sitelocal? = !(a = __v6).nil? && a.getbyte(0) == 0xfe && a.getbyte(1) & 0xc0 == 0xc0
    def ipv6_unique_local? = !(a = __v6).nil? && a.getbyte(0) & 0xfe == 0xfc
    def ipv6_v4mapped? = !(a = __v6).nil? && a.start_with?("\0".b * 10 + "\xff\xff".b)
    def ipv6_v4compat? = !(a = __v6).nil? && a.start_with?("\0".b * 12) && a.byteslice(12, 4).unpack1("N") > 1

    { nodelocal: 1, linklocal: 2, sitelocal: 5, orglocal: 8, global: 14 }.each do |name, scope|
      define_method(:"ipv6_mc_#{name}?") { ipv6_multicast? && __v6.getbyte(1) & 15 == scope }
    end

    def ipv6_to_ipv4
      return nil unless ipv6_v4mapped? || ipv6_v4compat?

      Addrinfo.__made(IO.__net_ip(__v6.byteslice(12, 4), 0, 0), Socket::PF_INET, socktype, protocol, canonname, @__shown)
    end

    # ---------- showing ----------

    def inspect_sockaddr = Addrinfo.__show(__address).b

    def self.__show(address)
      size = address.bytesize
      return "empty-sockaddr" if size == 0
      return "too-short-sockaddr" if size < 2

      family, port, = IO.__net_parts(address)
      case family
      when Socket::AF_UNSPEC then "UNSPEC"
      when Socket::AF_INET
        its = Socket.__size(:IN)
        text = (4..7).map { |i| address.getbyte(i) || "?" }.join(".")
        text += size > 4 ? (port == 0 ? "" : ":#{port}") : ":?"
        size == its ? text : "#{text} (#{size} bytes for #{its} bytes sockaddr_in)"
      when Socket::AF_INET6
        its = Socket.__size(:IN6)
        return "too-short-AF_INET6-sockaddr #{size} bytes" if size < its

        host = Socket.__text_of(address, Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV)[0]
        text = port == 0 ? host : "[#{host}]:#{port}"
        size > its ? "#{text}(sockaddr #{size - its} bytes too long)" : text
      when Socket::AF_UNIX
        return "too-short-AF_UNIX-sockaddr" if size < Socket.__size(:PATH_AT)

        path = Socket.__unix_path(address)
        if path.empty? then "empty-path-AF_UNIX-sockaddr"
        elsif path.match?(/\A[!-~]+\z/n) then path.start_with?("/") ? path : "UNIX #{path}"
        else "UNIX#{path.unpack("C*").map { |byte| ":%02x" % byte }.join}"
        end
      else
        return __show_packet(address) if Socket.const_defined?(:AF_PACKET) && family == Socket::AF_PACKET
        return __show_link(address) if Socket.const_defined?(:AF_LINK) && family == Socket::AF_LINK

        name = Socket.__name(:af, family)
        name ? "#{name} address format unknown" : "unknown address family #{family}"
      end
    end

    PACKETS__ = %w[HOST BROADCAST MULTICAST OTHERHOST OUTGOING].freeze

    # Linux's sockaddr_ll: family, protocol, interface, hardware type, packet type, and the hardware's address with its length.
    def self.__show_packet(address)
      size = address.bytesize
      parts = []
      parts << "protocol=#{address.unpack1("@2n")}" if size >= 4
      parts << (IO.__net_interface(index = address.unpack1("@4i")) || "ifindex=#{index}") if size >= 8
      parts << "hatype=#{address.unpack1("@8S")}" if size >= 10
      parts << (PACKETS__[kind = address.getbyte(10)] || "pkttype=#{kind}") if size >= 11
      length = address.getbyte(11)
      parts << (length ? "halen=#{length}" : "") if size != 12 + length.to_i
      parts << "hwaddr#{address.byteslice(12, length).unpack("C*").each_with_index.map { |byte, i| "#{i == 0 ? "=" : ":"}%02x" % byte }.join}" if size > 12
      parts << "(#{size} bytes for #{Socket.__size(:PACKET)} bytes sockaddr_ll)" if length.nil? || 12 + length != size
      "PACKET[#{parts.join(" ")}]"
    end

    # The BSDs' sockaddr_dl: length, family, interface, type, three lengths, then name and hardware address.
    def self.__show_link(address)
      name_length, length = address.getbyte(5).to_i, address.getbyte(6).to_i
      name = address.byteslice(8, name_length)
      its = address.byteslice(8 + name_length, length)
      parts = [name.nil? || address.bytesize <= 8 ? "?" : name]
      parts << its.unpack("C*").map { |byte| "%02x" % byte }.join(":") if its && !its.empty?
      if address.bytesize < 8 + name_length + length + address.getbyte(7).to_i
        parts << "(#{address.bytesize} bytes for 20 bytes sockaddr_dl)"
      end
      "LINK[#{parts.join(" ")}]"
    end

    def inspect
      text = "#<#{self.class}: #{Addrinfo.__show(__address)}"
      text << " #{Socket.__name(:pf, @__pfamily) || "PF_???(#{@__pfamily})"}" if @__pfamily != 0 && @__pfamily != afamily
      ip = @__pfamily == Socket::PF_INET || @__pfamily == Socket::PF_INET6
      if ip && @__type == Socket::SOCK_STREAM && [0, Socket::IPPROTO_TCP].include?(@__protocol) then text << " TCP"
      elsif ip && @__type == Socket::SOCK_DGRAM && [0, Socket::IPPROTO_UDP].include?(@__protocol) then text << " UDP"
      else
        text << " #{Socket.__name(:type, @__type) || "SOCK_???(#{@__type})"}" if @__type != 0
        text << " #{ip && Socket.__name(:protocol, @__protocol) || "UNKNOWN_PROTOCOL(#{@__protocol})"}" if @__protocol != 0
      end
      text << " #{@__canonical}" if @__canonical
      text << " (#{@__shown})" if @__shown
      text << ">"
    end

    def marshal_dump
      address = __address
      family = afamily
      named = lambda do |kind, value, what|
        Socket.__name(kind, value) || raise(SocketError, "#{what}: #{value}")
      end
      pfamily = named[:pf, @__pfamily, "unknown protocol family"]
      type = @__type == 0 ? 0 : named[:type, @__type, "unknown socktype"]
      protocol = 0
      if @__protocol != 0
        raise SocketError, "unknown protocol: #{@__protocol}" unless Socket.__ip?(family)

        protocol = named[:protocol, @__protocol, "unknown IP protocol"]
      end
      its = named[:af, family, "unknown address family"]
      where = family == Socket::AF_UNIX ? Socket.__unix_path(address) : Socket.__text_of(address, Socket::NI_NUMERICHOST | Socket::NI_NUMERICSERV)
      [its, where, pfamily, type, protocol, @__canonical, @__shown]
    end

    def marshal_load(parts)
      raise TypeError, "already initialized socket address" if @__address

      parts = Errno.__ary(parts)
      number = ->(kind, given, what) { Socket.__value(kind, Errno.__str(given)) || raise(TypeError, what) }
      family = number[:family, parts[0], "unexpected address family"]
      pfamily = number[:family, parts[2], "unexpected protocol family"]
      type = parts[3] == 0 ? 0 : number[:type, parts[3], "unexpected socktype"]
      protocol = 0
      if parts[4] != 0
        Errno.__str(parts[4])
        raise TypeError, "unexpected protocol" unless Socket.__ip?(family)

        protocol = number[:protocol, parts[4], "unexpected protocol"]
      end
      canonical, shown = parts[5, 2].map { |text| text.nil? ? nil : Errno.__str(text) }
      if family == Socket::AF_UNIX
        path = Errno.__str(parts[1])
        address = IO.__net_unix(path)
        raise SocketError, "too long AF_UNIX path (#{path.bytesize} bytes given but #{Socket.__size(:PATH)} bytes max)" unless address

        address = address.ljust(Socket.__size(:UNIX), "\0".b)
      else
        host, port = Errno.__ary(parts[1])
        address = Socket.__look(host, port, pfamily, type, protocol, Socket::AI_NUMERICHOST | Socket::AI_NUMERICSERV)[0][3]
      end
      __set(address, pfamily, type, protocol, canonical, shown)
    end
  end

  # ---------- options and control messages ----------

  # What options and control messages share: numbers and bytes with names for them.
  Socket::Shown__ = proc do
    def family = @__family
    def level = @__level
    def data = Errno.__str(@__data)

    def __int_in(data)
      return data.unpack1("i") if data.bytesize == 4

      raise TypeError, "size differ.  expected as sizeof(int)=4 but #{data.bytesize}"
    end

    def __time(data, digits)
      seconds, part = data.unpack("q2")
      "#{Time.at(seconds).strftime("%Y-%m-%d %H:%M:%S")}.#{part.to_s.rjust(digits, "0")}"
    end

    # "INET SOCKET REUSEADDR": family, level, and the option or type.
    def __title(number, other, level_name)
      family = Socket.__name(:family, @__family, short: true) || "family:#{@__family}"
      if @__level == Socket::SOL_SOCKET then its = "SOCKET"
      elsif Socket.__ip?(@__family) then its = Socket.__name(:ip_level, @__level, short: true)
      end
      kind = @__level == Socket::SOL_SOCKET ? socket_kind : Socket.__option_kind(@__family, @__level)
      name = kind && Socket.__name(kind, number, short: true)
      "#<#{self.class}: #{family} #{its || "#{level_name}:#{@__level}"} #{name || "#{other}:#{number}"}"
    end
  end

  class Socket::Option
    class_eval(&Socket::Shown__)

    class << self
      def __made(family, level, option, data) = __alloc.__set(family, level, option, data)

      def __pack(family, level, option, data)
        family = Socket.__number(:family, family)
        level = Socket.__level(family, level)
        __made(family, level, Socket.__option(family, level, option), data)
      end

      def int(family, level, option, value) = __pack(family, level, option, [Integer.__int32(value)].pack("i"))
      def byte(family, level, option, value) = __pack(family, level, option, [Integer.__int32(value) & 255].pack("C"))
      def bool(family, level, option, value) = __pack(family, level, option, [value ? 1 : 0].pack("i"))

      def linger(on, seconds)
        on = Integer.try_convert(on) ? Integer.__int32(on) : on ? 1 : 0
        __new(:UNSPEC, :SOCKET, :LINGER, [on, Integer.__int32(seconds)].pack("ii"))
      end

      # Linux takes an int here, the BSDs a byte.
      def __small = RUBY_PLATFORM.include?("linux") ? :int : :byte
      def ipv4_multicast_ttl(value) = __send__(__small, :INET, :IP, :MULTICAST_TTL, value)
      def ipv4_multicast_loop(value) = __send__(__small, :INET, :IP, :MULTICAST_LOOP, value)
    end

    def __set(family, level, option, data)
      @__family = family
      @__level = level
      @__option = option
      @__data = data
      self
    end

    def initialize(family, level, option, data)
      @__family = Socket.__number(:family, family)
      @__level = Socket.__level(@__family, level)
      @__option = Socket.__option(@__family, @__level, option)
      @__data = Errno.__str(data)
    end

    def optname = @__option
    def to_s = data
    def int = __int_in(data)

    def byte
      return data.unpack1("C") if data.bytesize == 1

      raise TypeError, "size differ.  expected as sizeof(char)=1 but #{data.bytesize}"
    end

    def bool = data.bytesize == 1 ? data.getbyte(0) != 0 : __int_in(data) != 0

    def linger
      raise TypeError, "linger socket option expected" unless @__level == Socket::SOL_SOCKET && @__option == Socket::SO_LINGER
      raise TypeError, "size differ.  expected as sizeof(struct linger)=8 but #{data.bytesize}" if data.bytesize != 8

      on, seconds = data.unpack("ii")
      [{ 0 => false, 1 => true }.fetch(on, on), seconds]
    end

    %w[ttl loop].each do |what|
      define_method(:"ipv4_multicast_#{what}") do
        unless [@__family, @__level, @__option] == [Socket::AF_INET, Socket::IPPROTO_IP, Socket.const_get("IP_MULTICAST_#{what.upcase}")]
          raise TypeError, "ipv4_multicast_#{what} socket option expected"
        end
        __send__(Socket::Option.__small)
      end
    end

    def unpack(template) = data.unpack(template)

    def inspect
      name = Socket.__name(__kind || :local, @__option, short: true)
      title = if @__family == Socket::AF_UNIX && @__level != Socket::SOL_SOCKET
                "#<#{self.class}: UNIX level:#{@__level} #{name || "optname:#{@__option}"}"
              else __title(@__option, "optname", "level")
              end
      "#{title} #{__inside(name) || data.dump}>"
    end

    private

    def socket_kind = :so
    def __kind = @__level == Socket::SOL_SOCKET ? :so : Socket.__option_kind(@__family, @__level)

    INTS__ = {
      so: %w[DEBUG ACCEPTCONN BROADCAST REUSEADDR KEEPALIVE OOBINLINE SNDBUF RCVBUF DONTROUTE RCVLOWAT SNDLOWAT],
      ipv6: %w[MULTICAST_HOPS UNICAST_HOPS V6ONLY], tcp: %w[NODELAY]
    }.freeze

    # The value as it is shown, or nil when nothing is known of it.
    def __inside(name)
      data = self.data
      size = data.bytesize
      int = data.unpack1("i") if size == 4
      kind = __kind
      return int&.to_s if INTS__[kind]&.include?(name)

      case [kind, name]
      in [:so, "ERROR"] then int && "#{Errno.__text(int)} (#{int})"
      in [:so, "TYPE"] then int && (Socket.__name(:type, int) || int.to_s)
      in [:so, "LINGER"]
        return nil if size != 8

        on, seconds = data.unpack("ii")
        "#{{ 0 => "off", 1 => "on" }.fetch(on) { "on(#{on})" }} #{seconds}sec"
      in [:so, "RCVTIMEO" | "SNDTIMEO"] then size == 16 ? "%d.%06dsec" % data.unpack("qi") : nil
      in [:so, "PEERCRED"] then size == 12 ? "pid=%d euid=%d egid=%d (ucred)" % data.unpack("III") : nil
      in [:ip, "MULTICAST_IF"] then size == 4 ? IO.__net_show(data) : __mreq(data)
      in [:ip, "ADD_MEMBERSHIP" | "DROP_MEMBERSHIP"] then size == 8 ? "#{IO.__net_show(data.byteslice(0, 4))} #{IO.__net_show(data.byteslice(4, 4))}" : __mreq(data)
      in [:ip, "MULTICAST_LOOP" | "MULTICAST_TTL"]
        Socket::Option.__small == :int ? int&.to_s : (data.getbyte(0).to_s if size == 1)
      in [:ipv6, "MULTICAST_IF"] then int && (IO.__net_interface(int) || data.unpack1("I").to_s)
      in [:ipv6, "MULTICAST_LOOP"] then size == 4 ? data.unpack1("I").to_s : nil
      in [:ipv6, "JOIN_GROUP" | "LEAVE_GROUP"]
        return nil if size != 20

        index = data.unpack1("@16I")
        "#{IO.__net_show(data.byteslice(0, 16))} #{IO.__net_interface(index) || "interface:#{index}"}"
      in [:tcp, "INFO"] then __tcp_info(data)
      in [nil, "PEERCRED"] if @__family == Socket::AF_UNIX && @__level == 0 && size == 76
        version, user, many, *groups = data.unpack("IIsx2I16")
        "version=#{version} euid=#{user}#{" groups=#{groups.first(many).join(",")}" if many > 0} (xucred)"
      else nil
      end
    end

    def __mreq(data)
      return nil if data.bytesize != 12

      index = data.unpack1("@8i")
      "#{IO.__net_show(data.byteslice(0, 4))} #{IO.__net_show(data.byteslice(4, 4))} #{IO.__net_interface(index) || "ifindex:#{index}"}"
    end

    STATES__ = [nil, *%w[ESTABLISHED SYN_SENT SYN_RECV FIN_WAIT1 FIN_WAIT2 TIME_WAIT CLOSED CLOSE_WAIT LAST_ACK LISTEN CLOSING]].freeze
    OPTIONS__ = { 1 => "TIMESTAMPS", 2 => "SACK", 4 => "WSCALE", 8 => "ECN", 16 => "ECN_SEEN", 32 => "SYN_DATA" }.freeze
    COUNTS__ = %w[rto ato snd_mss rcv_mss unacked sacked lost retrans fackets last_data_sent last_ack_sent last_data_recv last_ack_recv pmtu
                rcv_ssthresh rtt rttvar snd_ssthresh snd_cwnd advmss reordering rcv_rtt rcv_space total_retrans].freeze

    # Linux's struct tcp_info. CRuby does not find its fields of less than a byte.
    def __tcp_info(data)
      its = Socket.__size(:TCP_INFO)
      return nil if its.nil? || data.bytesize < its

      state, congestion, retransmits, probes, backoff, options = data.unpack("C6")
      given = OPTIONS__.filter_map { |bit, name| options & bit != 0 && name }
      rest = options & ~OPTIONS__.keys.sum
      given << rest.to_s if rest != 0 || given.empty?
      text = "state=#{STATES__[state] || state} ca_state=#{%w[Open Disorder CWR Recovery Loss][congestion] || congestion} " \
             "retransmits=#{retransmits} probes=#{probes} backoff=#{backoff} options=#{given.join(",")}"
      COUNTS__.zip(data.unpack("@8I24")) do |name, count|
        text << " #{name}=" << case name
                                when "rto", "ato", "rtt", "rttvar", "rcv_rtt" then "%d.%06ds" % count.divmod(1_000_000)
                                when /\Alast_/ then "%d.%03ds" % count.divmod(1000)
                                else count.to_s
                                end
      end
      data.bytesize > its ? "#{text} (#{data.bytesize - its} bytes too long)" : text
    end
  end

  class Socket::AncillaryData
    class_eval(&Socket::Shown__)

    class << self
      def int(family, level, type, value)
        family = Socket.__number(:family, family)
        level = Socket.__level(family, level)
        __new(family, level, Socket.__message_type(family, level, type), [Integer.__int32(value)].pack("i"))
      end

      def unix_rights(*files)
        files.each { |file| raise TypeError, "IO expected" unless IO === file }
        __new(:UNIX, :SOCKET, :RIGHTS, files.map(&:fileno).pack("i*")).__holding(files)
      end

      def ip_pktinfo(address, index, to = nil)
        address = Socket.__sockaddr(address)
        index = Process.__unsigned(index)
        to = to.nil? ? address : Socket.__sockaddr(to)
        numbers = [["addr", "addr", address], ["spec_dat", "spec_dst", to]].map do |name, other, bytes|
          raise ArgumentError, "#{name} size different to AF_INET sockaddr" if bytes.bytesize != Socket.__size(:IN)

          family, _, number = IO.__net_parts(bytes)
          raise ArgumentError, "#{other} is not AF_INET sockaddr" if family != Socket::AF_INET

          number
        end
        __new(:INET, :IP, :PKTINFO, [index].pack("I") + numbers[1] + numbers[0])
      end

      def ipv6_pktinfo(address, index)
        address = Socket.__sockaddr(address)
        index = Process.__unsigned(index)
        raise ArgumentError, "addr size different to AF_INET6 sockaddr" if address.bytesize != Socket.__size(:IN6)

        family, _, number = IO.__net_parts(address)
        raise ArgumentError, "addr is not AF_INET6 sockaddr" if family != Socket::AF_INET6

        __new(:INET6, :IPV6, :PKTINFO, number + [index].pack("I"))
      end
    end

    def initialize(family, level, type, data)
      @__family = Socket.__number(:family, family)
      @__level = Socket.__level(@__family, level)
      @__type = Socket.__message_type(@__family, @__level, type)
      @__data = Errno.__str(data)
    end

    def type = @__type
    def int = __int_in(data)

    def cmsg_is?(level, type)
      level = Socket.__level(@__family, level)
      type = Socket.__message_type(@__family, level, type)
      @__level == level && @__type == type
    end

    def __holding(files)
      @__files = files
      self
    end

    # The files that came with a message.
    def __take(numbers)
      @__files = numbers.map do |number|
        kind = IO.__net_is(number)
        raise SocketError, "invalid fd in SCM_RIGHTS" if kind < 0

        kind == 1 ? Socket.__alloc.__adopt(number) : IO.for_fd(number, IO::RDWR)
      rescue Errno::EINVAL
        IO.for_fd(number)
      end.freeze
    end

    def unix_rights
      return @__files if @__level == Socket::SOL_SOCKET && @__type == Socket::SCM_RIGHTS

      raise TypeError, "SCM_RIGHTS ancillary data expected"
    end

    def timestamp
      if @__level == Socket::SOL_SOCKET && data.bytesize == 16
        case Socket.__name(:scm, @__type, short: true)
        when "TIMESTAMP" then return Time.at(*data.unpack("qi"))
        when "TIMESTAMPNS" then return Time.at(*data.unpack("qq"), :nsec)
        end
      end
      raise TypeError, "timestamp ancillary data expected"
    end

    def ip_pktinfo
      unless @__level == Socket::IPPROTO_IP && @__type == Socket::IP_PKTINFO && data.bytesize == 12
        raise TypeError, "IP_PKTINFO ancillary data expected"
      end
      from, to = [8, 4].map { |at| Addrinfo.__made(IO.__net_ip(data.byteslice(at, 4), 0, 0), Socket::PF_INET, 0, 0) }
      [from, data.unpack1("I"), to]
    end

    def ipv6_pktinfo
      unless @__level == Socket::IPPROTO_IPV6 && @__type == Socket::IPV6_PKTINFO && data.bytesize == 20
        raise TypeError, "IPV6_PKTINFO ancillary data expected"
      end
      index = data.unpack1("@16I")
      number = data.byteslice(0, 16)
      local = number.getbyte(0) == 0xfe && number.getbyte(1) & 0xc0 == 0x80
      [Addrinfo.__made(IO.__net_ip(number, 0, local ? index : 0), Socket::PF_INET6, 0, 0), index]
    end

    def ipv6_pktinfo_addr = ipv6_pktinfo[0]
    def ipv6_pktinfo_ifindex = ipv6_pktinfo[1]
    def inspect = "#{__title(@__type, "cmsg_type", "cmsg_level")} #{__inside || data.dump}>"

    private

    def socket_kind = :scm

    def __inside
      data = self.data
      if @__level == Socket::SOL_SOCKET
        case Socket.__name(:scm, @__type, short: true)
        when "TIMESTAMP" then data.bytesize == 16 ? __time(data, 6) : nil
        when "TIMESTAMPNS" then data.bytesize == 16 ? __time(data, 9) : nil
        when "RIGHTS" then !data.empty? && data.bytesize % 4 == 0 ? data.unpack("i*").join(" ") : nil
        when "CREDENTIALS" then data.bytesize == 12 ? "pid=%d uid=%d gid=%d (ucred)" % data.unpack("III") : nil
        end
      elsif Socket.__ip?(@__family)
        case [Socket.__option_kind(@__family, @__level), Socket.__name(Socket.__option_kind(@__family, @__level) || :local, @__type, short: true)]
        in [:ip, "RECVDSTADDR"] then data.bytesize == 4 ? IO.__net_show(data) : nil
        in [:ip, "PKTINFO"]
          return nil if data.bytesize != 12

          index = data.unpack1("I")
          "#{IO.__net_show(data.byteslice(8, 4))} #{IO.__net_interface(index) || "ifindex:#{index}"} spec_dst:#{IO.__net_show(data.byteslice(4, 4))}"
        in [:ipv6, "PKTINFO"]
          return nil if data.bytesize != 20

          index = data.unpack1("@16i")
          "#{IO.__net_show(data.byteslice(0, 16))} #{IO.__net_interface(index) || "ifindex:#{index}"}"
        else nil
        end
      end
    end
  end

  class Socket::Ifaddr
    class << self
      undef_method :new, :allocate

      def __made(parts)
        made = __blank
        made.__set(parts)
      end
    end

    attr_reader :name, :flags, :ifindex

    def __set(parts)
      @__parts = parts
      @name = parts[0].force_encoding(Encoding.default_external)
      @flags, @ifindex = parts[1].unpack("Ii")
      self
    end

    def __part(i) = @__parts[i].empty? ? nil : Addrinfo.__made(@__parts[i], IO.__net_parts(@__parts[i])[0], 0, 0)
    def addr = __part(2)
    def netmask = __part(3)
    def broadaddr = __part(4)
    def dstaddr = __part(5)

    FLAGS__ = %w[UP BROADCAST DEBUG LOOPBACK POINTOPOINT RUNNING NOARP PROMISC NOTRAILERS ALLMULTI SIMPLEX MASTER SLAVE MULTICAST PORTSEL
               AUTOMEDIA DYNAMIC LOWER_UP DORMANT ECHO].freeze

    def inspect
      flags = @flags
      names = FLAGS__.filter_map do |name|
        next unless Socket.const_defined?("IFF_#{name}") && (bit = Socket.const_get("IFF_#{name}")) & flags != 0

        flags &= ~bit
        name
      end
      names << "%#x" % flags if flags != 0
      text = "#<#{self.class} #{@name}"
      text << " #{names.join(",")}" unless names.empty?
      ["", "netmask=", "broadcast=", "dstaddr="].each_with_index do |title, i|
        text << " #{title}#{Addrinfo.__show(@__parts[2 + i])}" unless @__parts[2 + i].empty?
      end
      text << ">"
    end
  end
end
