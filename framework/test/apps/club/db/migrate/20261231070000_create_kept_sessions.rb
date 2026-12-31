require "base64"
require "digest"

# Sessions kept in the database (CLUB_SESSIONS=db), with two that are there from the start: one of plain things, as
# the club's pages read them, and one that holds a symbol, which is more than a page here may read.
class CreateKeptSessions < ActiveRecord::Migration[8.1]
  def up
    create_table :kept_sessions do |t|
      t.string :session_id, null: false
      t.text :data
      t.timestamps
    end
    add_index :kept_sessions, :session_id, unique: true
    add_index :kept_sessions, :updated_at
    token = Base64.urlsafe_encode64("k" * 32, padding: false)
    rows = { "a" * 32 => { "_csrf_token" => token, "seen" => "once", "count" => 3, "tags" => [ "x", "y & z" ], "nest" => { "deep" => true, "none" => nil } },
             "b" * 32 => { "_csrf_token" => token, "seen" => :once } }
    rows.each do |id, data|
      execute "INSERT INTO kept_sessions (session_id, data, created_at, updated_at) VALUES (#{quote("2::#{Digest::SHA256.hexdigest(id)}")}, " \
              "#{quote(Base64.encode64(Marshal.dump(data)))}, '2026-12-31 07:00:00', '2026-12-31 07:00:00')"
    end
  end

  def down = drop_table(:kept_sessions)
end
