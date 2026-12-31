class CreateRichTexts < ActiveRecord::Migration[8.1]
  def change
    create_table :action_text_rich_texts do |t|
      t.string :name, null: false
      t.text :body
      t.references :record, null: false, polymorphic: true, index: false
      t.timestamps
      t.index [ :record_type, :record_id, :name ], name: "index_action_text_rich_texts_uniqueness", unique: true
    end
    reversible do |way|
      way.up do
        now = connection.quote("2026-12-31 06:00:00")
        { 1 => "<div>Doors at <strong>six</strong>, <em>sharp</em>.<br>Bring a <a href=\"/a?b=1&amp;c=2\">friend</a> &amp; a coat</div><ul><li>one</li><li>two<ol><li>deep</li></ol></li></ul><blockquote>said</blockquote><script>x()</script><pre>a  b</pre>",
          2 => "", 5 => "<div> <br></div>" }.each do |id, body|
          execute "INSERT INTO action_text_rich_texts (name, body, record_type, record_id, created_at, updated_at) VALUES ('notice', #{connection.quote(body)}, 'Board', #{id}, #{now}, #{now})"
        end
      end
    end
  end
end
