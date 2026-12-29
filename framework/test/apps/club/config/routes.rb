Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token
  resources :articles do
    resources :comments, only: %i[create destroy]
    post :publish, on: :member
  end
  get "up" => "rails/health#show", as: :rails_health_check
  root "articles#index"
end
