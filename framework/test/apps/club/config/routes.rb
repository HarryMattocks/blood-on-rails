Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token
  get "articles/newest" => redirect("/articles?q=4")
  get "articles/old-:year" => "pages#show", defaults: { page: "old" }
  resources :articles do
    resources :comments, only: %i[create destroy]
    post :publish, on: :member
    resource :preview, only: :show
  end
  resource :preferences, only: %i[show update destroy]
  get "answers/:how" => "answers#show"
  get "rules" => "rules#show"
  get "reports/:what" => "reports#show"
  post "reports/:id" => "reports#touch"
  get "library/colours" => "library#colours"
  get "library/desk" => "library#desk"
  get "library/:what" => "library#show"
  scope "(:lang)", lang: /en|fr|zh\-hans/ do
    get "about" => "pages#show", as: :about, defaults: { page: "about" }
    get "team/:name" => "pages#show", as: :team, constraints: { name: /[a-z.]+/ }, defaults: { page: "team" }
  end
  get "n/:page" => "pages#show", constraints: { page: /\d+/ }
  get "n/:page" => "pages#show", defaults: { kind: "word" }
  get "plain/:page" => "pages#show", format: false
  get "notes.txt" => "pages#show", defaults: { page: "notes" }
  get "files/*path" => "rules#show"
  get "up" => "rails/health#show", as: :rails_health_check
  root "articles#index"
end
