# Router-like chain of Hash#each with case dispatch
ROUTES = {
  "/health" => :health,
  "/login" => :login,
  "/logout" => :logout,
  "/users" => :users_index,
  "/posts" => :posts_index,
  "/comments" => :comments_index,
  "/settings" => :settings,
  "/admin/stats" => :admin_stats,
  "/api/v1/items" => :api_items,
  "/api/v1/orders" => :api_orders,
}

def dispatch(verb, path)
  ROUTES.each do |pattern, handler|
    next unless pattern == path
    return case verb
    when :get
      case handler
      when :health then 200
      when :users_index, :posts_index then 201
      when :api_items, :api_orders then 202
      else 204
      end
    when :post
      case handler
      when :login, :logout then 302
      when :api_orders then 201
      else 405
      end
    when :delete
      handler == :comments_index ? 204 : 405
    else
      400
    end
  end
  404
end

requests = [
  [:get, "/health"],
  [:post, "/login"],
  [:get, "/users"],
  [:get, "/api/v1/orders"],
  [:post, "/api/v1/orders"],
  [:delete, "/comments"],
  [:get, "/missing"],
  [:put, "/settings"],
]

def run_router(requests, n)
  sum = 0
  len = requests.length
  i = 0
  while i < n
    req = requests[i % len]
    sum += dispatch(req[0], req[1])
    i += 1
  end
  sum
end

runs = (ENV["BENCH_RUNS"] || 3).to_i
run_router(requests, 500)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_router(requests, 200_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
