# C extensions: see docs/C-EXTENSIONS.md.
class << RubyVM::FrozenCore
  # Loads the file and calls its Init function, which has the file's name up to the first dot.
  def __run_extension(path)
    name = File.basename(path)
    name = name[0, name.index(".") || name.size]
    done = __open(path, "Init_#{name}")
    raise LoadError.new("#{done} - #{path}", path: path) unless done == true
  end
end

# `require "objspace"`, whose own C looks into CRuby's heap.
module ObjectSpace
  class << self
    def memsize_of(object) = RubyVM::FrozenCore.__memsize(object)
    def memsize_of_all(type = nil) = (type ? each_object(type) : each_object).sum { |object| memsize_of(object) }
  end
end
RubyVM::FrozenCore.built_in["objspace"] = true

class Thread
  # For rb_thread_local_aref of the running thread.
  def __c_locals = __now_fiber.__locals
end
