# The modules a page needs: what each one imports is read from its own source, once.
module ModulesHelper
  IMPORT = /(?:\bfrom|^\s*import)\s*["']([^"']+)["']/
  KNOWN = Concurrent::Map.new
  READ = Concurrent::Map.new

  def drawn_modules(names)
    @every_module = true if names.size > 1
    module_closure(names).filter_map do |name|
      url, package = known_modules[name]
      next unless url
      tag.link(rel: "modulepreload", href: url, integrity: package.integrity, data: { path: package.path, name: package.name })
    end
  end

  def native_drawn? = request.user_agent.to_s.include?("Club/")

  private
    def known_modules
      @known_modules ||= KNOWN.compute_if_absent([ "v1", config.asset_host, @every_module, native_drawn? ]) do
        Rails.application.importmap.preloaded_module_packages(resolver: self).to_h { |url, package| [ package.name, [ url, package ].freeze ] }.freeze
      end
    end

    def module_closure(names)
      seen = []
      queue = names.dup
      while (name = queue.shift)
        next if seen.include?(name) || !known_modules.key?(name)
        seen << name
        queue.concat(module_imports(name))
      end
      seen
    end

    def module_imports(name)
      asset = Rails.application.assets.load_path.find(known_modules.dig(name, 1).path)
      return [] unless asset
      READ.compute_if_absent(asset.digest) { asset.content.to_s.scan(IMPORT).flatten.uniq.freeze }
    end
end
