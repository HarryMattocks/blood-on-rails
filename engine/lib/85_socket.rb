# The half of the socket library that is Ruby in CRuby too: connecting and serving by name.
RubyVM::FrozenCore.built_in["socket"] = lambda do
  RubyVM::FrozenCore.__start("socket.so")
  RubyVM::FrozenCore.__start("io/wait")

  class Addrinfo
    # Another address of the same kind, given as an Addrinfo, a host and a port, or a path.
    def family_addrinfo(*args)
      raise ArgumentError, "no address specified" if args.empty?

      if Addrinfo === (address = args.first)
        raise ArgumentError, "too many arguments" if args.size != 1
        raise ArgumentError, "Addrinfo type mismatch" if pfamily != address.pfamily || socktype != address.socktype

        address
      elsif ip?
        raise ArgumentError, "IP address needs host and port but #{args.size} arguments given" if args.size != 2

        Addrinfo.getaddrinfo(*args, pfamily, socktype, protocol)[0]
      elsif unix?
        raise ArgumentError, "UNIX socket needs single path argument but #{args.size} arguments given" if args.size != 1

        Addrinfo.unix(address)
      else raise ArgumentError, "unexpected family"
      end
    end

    def connect_internal(local, timeout = nil, &block)
      __socket(block) do |socket|
        socket.bind(local) if local
        next socket.connect(self) unless timeout

        until socket.connect_nonblock(self, exception: false) == 0
          socket.wait_writable(timeout) || raise(Errno::ETIMEDOUT, "user specified timeout")
        end
      end
    end
    protected :connect_internal

    def connect(timeout: nil, &block) = connect_internal(nil, timeout, &block)
    def connect_from(*args, timeout: nil, &block) = connect_internal(family_addrinfo(*args), timeout, &block)
    def connect_to(*args, timeout: nil, &block) = family_addrinfo(*args).connect_internal(self, timeout, &block)

    def bind(&block)
      __socket(block) do |socket|
        socket.setsockopt(:SOCKET, :REUSEADDR, 1)
        socket.bind(self)
      end
    end

    def listen(backlog = Socket::SOMAXCONN, &block)
      __socket(block) do |socket|
        socket.setsockopt(:SOCKET, :REUSEADDR, 1) unless pfamily == Socket::PF_UNIX
        socket.bind(self)
        socket.listen(backlog)
      end
    end

    # A socket for this address that the block here gets ready. It is the program's, or its block's.
    def __socket(block)
      socket = Socket.__new(pfamily, socktype, protocol)
      begin
        socket.ipv6only! if ipv6?
        yield socket
      rescue Exception
        socket.close
        raise
      end
      block ? Socket.__using(socket, block) : socket
    end

    def self.foreach(host, service, family = nil, type = nil, protocol = nil, flags = nil, timeout: nil, &block)
      getaddrinfo(host, service, family, type, protocol, flags, timeout: timeout).each(&block)
    end
  end

  class BasicSocket
    # The address others can connect to.
    def connect_address
      address = local_address
      if address.ip?
        raise SocketError, "unbound IPv#{address.ipv4? ? 4 : 6} socket" if address.ip_port == 0

        mine = { "0.0.0.0" => address.ipv4? ? "127.0.0.1" : "::1", "::" => "::1", "::ffff:0.0.0.0" => "::1" }[address.ip_address]
        return address unless mine

        Addrinfo.__new([address.ipv4? ? "AF_INET" : "AF_INET6", address.ip_port, nil, mine], address.pfamily, address.socktype, address.protocol)
      else
        raise SocketError, "unbound Unix socket" if address.unix? && address.unix_path == ""

        address
      end
    end
  end

  class Socket
    def ipv6only! = setsockopt(:IPV6, :V6ONLY, 1)

    # A message's sender and receiver, for a server of messages.
    class UDPSource
      attr_reader :remote_address, :local_address

      def initialize(remote_address, local_address, &reply)
        @remote_address = remote_address
        @local_address = local_address
        @reply_proc = reply
      end

      def inspect = "#<#{self.class}: #{@remote_address.inspect_sockaddr} to #{@local_address.inspect_sockaddr}>"
      def reply(message) = @reply_proc.call(message)
    end

    class << self
      def __using(socket, block)
        block.call(socket)
      ensure
        socket.close
      end

      def __using_all(sockets, block)
        return sockets unless block

        begin
          block.call(sockets)
        ensure
          sockets.each(&:close)
        end
      end

      def tcp(host, port, local_host = nil, local_port = nil, connect_timeout: nil, resolv_timeout: nil, &block)
        locals = Addrinfo.getaddrinfo(local_host, local_port, nil, :STREAM, nil) if !local_host.nil? || !local_port.nil?
        error = nil
        Addrinfo.foreach(host, port, nil, :STREAM, timeout: resolv_timeout) do |address|
          local = locals&.find { |one| one.afamily == address.afamily }
          next if locals && !local

          begin
            socket = local ? address.connect_from(local, timeout: connect_timeout) : address.connect(timeout: connect_timeout)
          rescue SystemCallError => error
            next
          end
          return block ? __using(socket, block) : socket
        end
        raise error || SocketError.__new("no appropriate local address")
      end

      # A port that is free for every address.
      def ip_sockets_port0(addresses, reuse)
        sockets = []
        port = nil
        begin
          addresses.each do |address|
            begin
              socket = Socket.__new(address.pfamily, address.socktype, address.protocol)
            rescue SystemCallError
              next
            end
            sockets << socket
            socket.ipv6only! if address.ipv6?
            socket.setsockopt(:SOCKET, :REUSEADDR, 1) if reuse
            socket.bind(port ? address.family_addrinfo(address.ip_address, port) : address)
            port ||= socket.local_address.ip_port
          end
        rescue Errno::EADDRINUSE
          sockets.each(&:close).clear
          port = nil
          retry
        rescue Exception
          sockets.each(&:close)
          raise
        end
        sockets
      end
      private :ip_sockets_port0

      def tcp_server_sockets(host = nil, port, &block)
        if port == 0
          sockets = ip_sockets_port0(Addrinfo.getaddrinfo(host, 0, nil, :STREAM, nil, AI_PASSIVE), true)
          begin
            sockets.each { |socket| socket.listen(SOMAXCONN) }
          rescue Exception
            sockets.each(&:close)
            raise
          end
        else
          sockets = __servers(Addrinfo.getaddrinfo(host, port, nil, :STREAM, nil, AI_PASSIVE), &:listen)
        end
        __using_all(sockets, block)
      end

      # What the block makes of each address, as long as it works for one.
      def __servers(addresses)
        error = nil
        sockets = []
        addresses.each do |address|
          sockets << yield(address)
        rescue SystemCallError => error
          next
        end
        raise error if sockets.empty?

        sockets
      rescue Exception
        sockets&.each(&:close)
        raise
      end

      def accept_loop(*sockets)
        sockets.flatten!(1)
        raise ArgumentError, "no sockets" if sockets.empty?

        loop do
          IO.select(sockets)[0].each do |server|
            socket, address = server.accept_nonblock(exception: false)
            yield socket, address unless socket == :wait_readable
          end
        end
      end

      def tcp_server_loop(host = nil, port, &block)
        tcp_server_sockets(host, port) { |sockets| accept_loop(sockets, &block) }
      end

      def udp_server_sockets(host = nil, port, &block)
        locals = ip_address_list
        addresses = Addrinfo.getaddrinfo(host, port, nil, :DGRAM, nil, AI_PASSIVE).flat_map do |address|
          # Each interface gets a socket, so that an answer comes from where the message went.
          next [address] unless address.ipv4? && address.ip_address == "0.0.0.0"

          locals.select(&:ipv4?).map { |one| Addrinfo.__new(one.to_sockaddr, :INET, :DGRAM, 0) }
        end
        addresses.uniq!(&:to_sockaddr)
        sockets = if port == 0 then ip_sockets_port0(addresses, false)
                  else __servers(addresses) { |address| Addrinfo.udp(address.ip_address, port).bind }
                  end
        sockets.each do |socket|
          address = socket.local_address
          socket.setsockopt(:IPV6, const_defined?(:IPV6_RECVPKTINFO) ? IPV6_RECVPKTINFO : IPV6_PKTINFO, 1) if address.ipv6? && address.ip_address == "::"
        end
        __using_all(sockets, block)
      end

      def udp_server_recv(sockets)
        sockets.each do |socket|
          message, from, _, *controls = socket.recvmsg_nonblock(exception: false)
          next if message == :wait_readable

          address = socket.local_address
          if address.ipv6? && (info = controls.find { |control| control.cmsg_is?(:IPV6, :PKTINFO) })
            address = Addrinfo.udp(info.ipv6_pktinfo_addr.ip_address, address.ip_port)
            source = UDPSource.__new(from, address) { |reply| socket.sendmsg(reply, 0, from, info) }
          else
            source = UDPSource.__new(from, address) { |reply| socket.send(reply, 0, from) }
          end
          yield message, source
        end
      end

      def udp_server_loop_on(sockets, &block)
        loop { udp_server_recv(IO.select(sockets)[0], &block) }
      end

      def udp_server_loop(host = nil, port, &block)
        udp_server_sockets(host, port) { |sockets| udp_server_loop_on(sockets, &block) }
      end

      def unix(path, &block)
        socket = Addrinfo.unix(path).connect
        block ? __using(socket, block) : socket
      end

      def unix_server_socket(path)
        unless unix_socket_abstract_name?(path)
          begin
            found = File.lstat(path)
          rescue Errno::ENOENT
            found = nil
          end
          File.unlink(path) if found&.socket? && found.owned?
        end
        socket = Addrinfo.unix(path).listen
        return socket unless block_given?

        begin
          yield socket
        ensure
          socket.close
          File.unlink(path) unless unix_socket_abstract_name?(path)
        end
      end

      def unix_server_loop(path, &block)
        unix_server_socket(path) { |server| accept_loop(server, &block) }
      end

      private

      def unix_socket_abstract_name?(path) = RUBY_PLATFORM.include?("linux") && /\A(\0|\z)/.match?(path)
    end
  end
end
