# IO.copy_stream, after CRuby's io.c.
class IO
  class << self
    def copy_stream(from, to, length = nil, offset = nil)
      length = length.nil? ? -1 : Integer.__int(length)
      offset = offset.nil? ? -1 : Integer.__int(offset)
      ours = []
      reader = __copy_end(from, ours) { |path| File.__new(path, File::RDONLY | File::NOCTTY) }
      reader&.readpartial(0)
      writer = __copy_end(to, ours) { |path| File.__new(path, File::WRONLY | File::CREAT | File::TRUNC | File::NOCTTY, 0o666) }
      if writer
        writer = writer.__out
        writer.fileno
        raise IOError, "not opened for writing" if writer.__mode(0, 0) & WRITES__ == 0

        writer.binmode
      end
      done = 0
      if offset < 0 && reader && (waiting = reader.__waiting) > 0
        waiting = length if length.between?(0, waiting)
        done = waiting == 0 ? 0 : __copy_text(writer || to, reader.readpartial(waiting))
        length -= done if length >= 0
      end
      writer&.flush
      return done if length == 0
      return done + __copy_by_hand(reader || from, reader, writer || to, length, offset) unless reader && writer

      done + __copy_files(reader, writer, length, offset)
    ensure
      ours&.each(&:close)
    end

    def __copy_end(given, ours)
      return nil if given.equal?(ARGF)
      return nil unless IO === given || String === given || given.respond_to?(:to_path)

      io = IO.try_convert(given)
      return io if io

      ours << (io = yield File.__path(given))
      io
    end

    def __copy_text(to, text)
      count = to.write(text)
      to.flush if IO === to
      Integer.__int(count)
    end

    # Between two streams the system can do it, mostly without the bytes passing through here.
    def __copy_files(reader, writer, length, offset)
      done = 0
      until length == 0
        got = __copy_stream(reader.fileno, writer.fileno, offset, length < 0 ? 1 << 40 : length)
        if got.nil? then return done + __copy_by_hand(reader, reader, writer, length, offset)
        elsif got == false then writer.wait_writable
        elsif got == 0 then break
        else
          done += got
          length -= got if length > 0
          offset += got if offset >= 0
        end
      end
      done
    end

    def __copy_by_hand(from, reader, to, length, offset)
      raise ArgumentError, "cannot specify src_offset for non-IO" if reader.nil? && offset >= 0

      done = 0
      buffer = "".b
      plain = reader.nil? && !from.respond_to?(:readpartial)
      until length == 0
        size = length < 0 ? 16_384 : [length, 16_384].min
        begin
          if offset >= 0
            reader.pread(size, offset, buffer)
            offset += buffer.bytesize
          elsif plain
            break if from.read(size, buffer).nil?
          else from.readpartial(size, buffer)
          end
          count = __copy_text(to, buffer)
        rescue EOFError
          break
        end
        done += count
        length -= count if length > 0
        break if plain && buffer.empty?
      end
      done
    end
  end
end
