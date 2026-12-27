class File < IO
  SEPARATOR = "/"
  Separator = "/"
  ALT_SEPARATOR = nil
  PATH_SEPARATOR = ":"

  class << self
    def __path(path) = path.respond_to?(:to_path) ? path.to_path : path.to_str

    def dirname(path, level = 1)
      path = __path(path)
      level.times { path = __dirname(path) }
      path
    end

    def __dirname(path)
      cut = path.bytesize
      cut -= 1 while cut > 1 && path.getbyte(cut - 1) == 47
      cut -= 1 while cut > 0 && path.getbyte(cut - 1) != 47
      return "." if cut == 0

      cut -= 1 while cut > 1 && path.getbyte(cut - 1) == 47
      path.byteslice(0, cut)
    end

    def basename(path, suffix = nil)
      path = __path(path)
      last = path.bytesize
      last -= 1 while last > 1 && path.getbyte(last - 1) == 47
      from = last
      from -= 1 while from > 0 && path.getbyte(from - 1) != 47
      from = last - 1 if from == last && last > 0
      base = path.byteslice(from, last - from)
      return base if suffix.nil?
      return base.delete_suffix(suffix) unless suffix == ".*"

      ext = extname(base)
      ext.empty? ? base : base.delete_suffix(ext)
    end

    def extname(path)
      base = __path(path)
      base = basename(base)
      at = base.bytesize - 1
      at -= 1 while at >= 0 && base.getbyte(at) != 46
      return "" if at <= 0 || (0...at).all? { |i| base.getbyte(i) == 46 }

      base.byteslice(at, base.bytesize - at)
    end

    def absolute_path?(path) = __path(path).start_with?("/")

    def join(*parts)
      out = nil
      parts.each do |part|
        part = Array === part ? join(*part) : __path(part)
        if out.nil? then out = part.dup
        elsif out.end_with?("/")
          out = out.byteslice(0, out.bytesize - 1) while part.start_with?("/") && out.end_with?("/")
          out = out + part
        elsif part.start_with?("/") then out = out + part
        else out = "#{out}/#{part}"
        end
      end
      out || ""
    end

    def expand_path(path, dir = nil)
      path = __path(path)
      if path.start_with?("~")
        path = ENV["HOME"] + path.byteslice(1, path.bytesize)
      elsif !path.start_with?("/")
        path = "#{dir ? expand_path(dir) : Dir.pwd}/#{path}"
      end
      out = []
      path.split("/").each do |part|
        next if part.empty? || part == "."

        part == ".." ? out.pop : out << part
      end
      "/#{out.join("/")}"
    end
    alias absolute_path expand_path
  end
end
