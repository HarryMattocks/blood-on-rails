Rails.application.routes.draw do
  # The club's ledger: every way of writing a record, and a page that reads the rows back.
  get "ledger" => "ledger#index"
  get "ledger/new" => "ledger#new"
  get "ledger/fields" => "ledger#fields"
  get "ledger/pins" => "ledger#pins"
  get "ledger/scoped" => "ledger#scoped"
  get "ledger/kept" => "ledger#kept"
  get "ledger/rounds" => "ledger#rounds"
  get "ledger/traced" => "ledger#traced"
  get "ledger/leaf/:id" => "ledger#leaf", as: :ledger_leaf
  # An address that ends like a file and has no place for a format.
  get "ledger/sheet.txt" => "ledger#kept", as: :ledger_sheet, format: false, defaults: { format: :text }
  post "ledger/pins" => "ledger#pin"
  post "ledger" => "ledger#create"
  patch "ledger/:id" => "ledger#update"
  post "ledger/do/:what" => "ledger#act"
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
  get "answers/:how" => "answers#show", as: :answers
  get "rules" => "rules#show"
  %w[cookies jar hours members].each { |leaflet| get "leaflets/#{leaflet}" => "leaflets##{leaflet}" }
  get "reports/:what" => "reports#show"
  get "drawn/feed/:id.rss" => "drawn#feed", as: :drawn_feed, format: false, defaults: { format: :rss }
  get "drawn/:how" => "drawn#show", as: :drawn
  # Addresses whose parts are made of names and texts.
  scope "prints", format: false do
    get ":kind-:page.xml" => "prints#show", constraints: { kind: /[a-z_]+(?:-old)?/, page: /\d+/ }, as: :print_page
    get ":kind.xml" => "prints#show", constraints: { kind: /[a-z_-]+/ }
    get ":token.m3u8" => "prints#show", as: :print_list
    get "window/:token/:part.:ext" => "prints#show", constraints: { ext: /ts|m4s/, part: /\w+/ }
    get "v:major.:minor/notes" => "prints#show"
  end
  get "prints/sheet-:id" => "prints#show", as: :print_sheet
  get "framed/:how" => "framed#show", as: :framed
  get "lent" => "framed#lent"
  get "scripts" => "scripts#show"
  get "board" => "boards#show"
  get "jottings" => "jottings#show"
  get "ways" => "ways#show"
  get "ways/plain" => "ways#plain"
  get "ways/encoding" => "ways#encoding"
  get "ways/raw" => "ways#raw"
  get "ways/jar" => "ways#jar"
  get "ways/snap" => "ways#snap"
  get "ways/nonce" => "ways#nonce"
  get "ways/notices" => "ways#notices"
  get "ways/strict" => "ways#strict"
  get "ways/page" => "ways#page"
  get "ways/all_loaded" => "ways#all_loaded"
  get "ways/notice_words" => "ways#notice_words"
  get "ways/shouty" => "ways#shouty"
  get "shelves" => "shelves#show"
  get "varied" => "varied#show"
  get "ways/kept" => "ways#kept"
  get "ways/format_name" => "ways#format_name"
  get "ways/seen" => "ways#seen"
  get "ways/provided" => "ways#provided"
  get "ways/sessioned" => "ways#sessioned"
  get "ways/jarred" => "ways#jarred"
  get "ways/desk" => "ways#desk"
  get "ways/stamped" => "ways#stamped"
  get "ways/linked" => "ways#linked"
  get "ways/forms" => "ways#forms"
  get "ways/imaged" => "ways#imaged"
  get "ways/others" => "ways#others"
  get "ways/attached" => "ways#attached"
  get "ways/marked" => "ways#marked"
  get "ways/failing" => "ways#failing"
  get "ways/stacked" => "ways#stacked"
  get "ways/either" => "ways#either"
  get "ways/escaped" => "ways#escaped"
  get "ways/sized" => "ways#sized"
  get "listed" => "listed#index"
  get "ways/any_at_all" => "ways#any_at_all"
  # A part of the address with a default: one that is not given is the default.
  get "members/:member_id/marks" => "ways#marked", as: :member_marks, defaults: { member_id: "me" }
  get "runs" => "runs#show"
  get "runs/booked" => "runs#booked"
  get "runs/kept" => "runs#kept"
  get "runs/picked" => "runs#picked"
  get "sources" => "sources#show"
  # An address made from a record and the options, as a fresh picture's is.
  direct :article_mark do |article, options|
    route_for :edit_article, article, v: article.updated_at.to_fs(:number), **options
  end
  direct :club_way do |options|
    route_for :ways, word: options[:word]
  end
  get "orders/text" => "orders#text"
  get "orders/made" => "orders#made"
  get "orders/:how" => "orders#show"
  get "feeds" => "feeds#show"
  get "fragments" => "fragments#page"
  get "fragments/cards" => "fragments#cards"
  get "fragments/house" => "fragments#house"
  get "fragments/hand" => "fragments#hand"
  get "fragments/near" => "fragments#near"
  get "fragments/many" => "fragments#many"
  post "reports/:id" => "reports#touch"
  get "library/colours" => "library#colours"
  get "library/hush" => "library#hush"
  get "library/desk" => "library#desk"
  get "library/knock" => "library#knock"
  get "library/ring" => "library#ring"
  post "library/checked" => "library#checked"
  get "library/export" => "library#export"
  get "library/marks" => "library#marks"
  get "library/recalled" => "library#recalled"
  get "library/quiet_door" => "library#quiet_door"
  get "library/unread" => "library#unread"
  get "library/section" => "library#section"
  get "library/shelved" => "library#shelved"
  get "library/shelf" => "library#shelf"
  get "library/lines" => "library#lines"
  get "library/stamps" => "library#stamps"
  get "library/margin" => "library#margin"
  get "library/kept_rows" => "library#kept_rows"
  get "library/nooks" => "library#nooks"
  get "scopes/each_block" => "scopes#each_block"
  get "scopes/map_block" => "scopes#map_block"
  get "scopes/times_block" => "scopes#times_block"
  get "scopes/nested" => "scopes#nested"
  get "scopes/nested_outer" => "scopes#nested_outer"
  get "scopes/helper_in_loop" => "scopes#helper_in_loop"
  get "scopes/helper_twice" => "scopes#helper_twice"
  get "scopes/partial_in_loop" => "scopes#partial_in_loop"
  get "scopes/memo" => "scopes#memo"
  get "scopes/lambda_twice" => "scopes#lambda_twice"
  get "scopes/or_and_plus" => "scopes#or_and_plus"
  get "scopes/if_assign" => "scopes#if_assign"
  get "scopes/rescued_name" => "scopes#rescued_name"
  get "scopes/case_arm" => "scopes#case_arm"
  get "scopes/retried" => "scopes#retried"
  get "scopes/while_loop" => "scopes#while_loop"
  get "scopes/until_loop" => "scopes#until_loop"
  get "scopes/loop_block" => "scopes#loop_block"
  get "scopes/outer_name" => "scopes#outer_name"
  get "scopes/chosen_range" => "scopes#chosen_range"
  get "scopes/worked_status" => "scopes#worked_status"
  get "scopes/packed" => "scopes#packed"
  get "scopes/leet" => "scopes#leet"
  get "scopes/asked_later" => "scopes#asked_later"
  get "scopes/enum_word" => "scopes#enum_word"
  get "scopes/call_or_value" => "scopes#call_or_value"
  get "scopes/matched" => "scopes#matched"
  get "scopes/found_or_empty" => "scopes#found_or_empty"
  get "scopes/kept_by_class" => "scopes#kept_by_class"
  get "scopes/digest_either" => "scopes#digest_either"
  get "scopes/last_name" => "scopes#last_name"
  get "scopes/random_word" => "scopes#random_word"
  get "scopes/loaded_either" => "scopes#loaded_either"
  get "scopes/own_token" => "scopes#own_token"
  get "scopes/keyed" => "scopes#keyed"
  get "scopes/base_ten" => "scopes#base_ten"
  get "scopes/names_and_rest" => "scopes#names_and_rest"
  get "scopes/squeezed" => "scopes#squeezed"
  get "library/tally" => "library#tally"
  get "library/once" => "library#once"
  get "library/json_merged" => "library#json_merged"
  get "library/side_door" => "library#side_door"
  get "library/back_door" => "library#back_door"
  get "seats/take" => "seats#take"
  get "seats/show" => "seats#show"
  get "seats/move" => "seats#move"
  get "seats/later" => "seats#later"
  get "seats/spoilt" => "seats#spoilt"
  get "seats/current_later" => "seats#current_later"
  get "seats/marking_later" => "seats#marking_later"
  get "seats/listen" => "seats#listen"
  get "seats/cheer" => "seats#cheer"
  get "seats/gone" => "seats#gone"
  get "seats/remark" => "seats#remark"
  get "seats/shelve" => "seats#shelve"
  get "seats/clash" => "seats#clash"
  get "seats/clash_loud" => "seats#clash_loud"
  get "seats/same" => "seats#same"
  get "seats/leave" => "seats#leave"
  get "seats/bump" => "seats#bump"
  get "seats/press" => "seats#press"
  get "seats/press_hard" => "seats#press_hard"
  get "library/hatch" => "library#hatch"
  get "library/spelled" => "library#spelled"
  get "library/pins" => "library#pins"
  get "library/thing" => "library#thing"
  get "library/afresh" => "library#afresh"
  get "library/said" => "library#said"
  get "library/told" => "library#told"
  get "library/each_time" => "library#each_time"
  get "library/way_back" => "library#way_back"
  get "library/word_list" => "library#word_list"
  get "library/unchanged" => "library#unchanged"
  get "library/pinned_lists" => "library#pinned_lists"
  get "library/ranked" => "library#ranked"
  get "library/slips" => "library#slips"
  get "library/picked" => "library#picked"
  get "library/circles" => "library#circles"
  scope "(:locale)", locale: /fr|ar/ do
    get "tongues" => "tongues#show", as: :tongues
    get "tongues/:word" => "tongues#show", as: :tongue
    get "spoken" => "spoken#show", as: :spoken
  end
  get "(:locale)/tongues-plain" => "tongues#show", as: :plain_tongues
  get "(:locale)/tongues-plain/:word" => "tongues#show", as: :plain_tongue
  get "library/pinned" => "library#pinned"
  get "library/held" => "library#held"
  get "library/spread" => "library#spread"
  get "library/turnstile" => "library#turnstile"
  get "library/doorway" => "library#doorway"
  post "library/streams" => "library#streams"
  get "library/streams" => "library#streams"
  get "library/stream" => "library#stream"
  get "library/streamed" => "library#streamed"
  get "library/guide" => "library#guide", as: :library_guide
  get "library/topics/:id" => "library#topic", as: :library_topic
  get "library/manual/:part" => "library#guide"
  get "library/handbook" => "library#guide"
  # One address for two: the first only for the desk's own host, as a screen on the wall asks for it.
  constraints(->(request) { request.host == "desk.example" }) { get "desk" => "library#index", as: :wall_desk }
  constraints(->(request) { request.host.end_with?(".org") }) { get "counter" => "library#guide", as: :counter }
  get "desk" => "articles#index", as: :desk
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
