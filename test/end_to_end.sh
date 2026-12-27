#!/bin/sh
# Makes a full Rails 8 app with login, associations and validations, then compares every native
# answer with Rails. The app is left in a temporary folder.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
bor="$here/../bin/bor"
dir="$(mktemp -d)"
echo "Working in $dir"
cd "$dir"
"$bor" new blog -- --skip-git --skip-docker --skip-solid --skip-ci > new.log 2>&1 || { tail -20 new.log; exit 1; }
cd blog
{
  bin/rails generate authentication
  bin/rails generate scaffold Post title:string body:text published:boolean views:integer rating:decimal user:references
  bin/rails generate model Comment post:references author:string body:text
} > ../generate.log 2>&1
cp "$here/fixtures/post.rb" app/models/post.rb
cp "$here/fixtures/seeds.rb" db/seeds.rb
export DATABASE_URL=sqlite3:storage/production.sqlite3 RAILS_ENV=production LOCAL=1 RAILS_LOG_LEVEL=error
bin/rails db:prepare assets:precompile > ../prepare.log 2>&1 || { tail -20 ../prepare.log; exit 1; }
"$bor" verify --dev
