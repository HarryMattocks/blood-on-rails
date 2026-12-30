# Attached files, as `rails active_storage:install` makes their tables, and three files to ask the addresses of.
class CreateStorage < ActiveRecord::Migration[8.1]
  def change
    create_table :active_storage_blobs do |t|
      t.string :key, null: false
      t.string :filename, null: false
      t.string :content_type
      t.text :metadata
      t.string :service_name, null: false
      t.bigint :byte_size, null: false
      t.string :checksum
      t.datetime :created_at, null: false
      t.index [ :key ], unique: true
    end
    create_table :active_storage_attachments do |t|
      t.string :name, null: false
      t.references :record, null: false, polymorphic: true, index: false
      t.references :blob, null: false
      t.datetime :created_at, null: false
      t.index [ :record_type, :record_id, :name, :blob_id ], name: :index_active_storage_attachments_uniqueness, unique: true
      t.foreign_key :active_storage_blobs, column: :blob_id
    end
    create_table :active_storage_variant_records do |t|
      t.belongs_to :blob, null: false, index: false
      t.string :variation_digest, null: false
      t.index [ :blob_id, :variation_digest ], name: :index_active_storage_variant_records_uniqueness, unique: true
      t.foreign_key :active_storage_blobs, column: :blob_id
    end
    reversible do |dir|
      dir.up do
        [ [ 1, "clubfile0000000000000000001a", "receipt one.png", "image/png", 1234 ], [ 2, "clubfile0000000000000000002b", "notes & more.pdf", "application/pdf", 99 ],
          [ 3, "clubfile0000000000000000003c", "Photo \u00e9.JPG", "image/jpeg", 50_000 ] ].each do |id, key, filename, type, size|
          execute "INSERT INTO active_storage_blobs (id, key, filename, content_type, metadata, service_name, byte_size, checksum, created_at) VALUES (#{id}, '#{key}', '#{filename}', '#{type}', '{\"identified\":true,\"analyzed\":true}', 'local', #{size}, 'Y2x1Yg==', '2026-12-30 11:00:00')"
        end
        [ [ 1, 3, 1 ], [ 2, 4, 2 ], [ 3, 9, 3 ] ].each do |id, entry, blob|
          execute "INSERT INTO active_storage_attachments (id, name, record_type, record_id, blob_id, created_at) VALUES (#{id}, 'receipt', 'Entry', #{entry}, #{blob}, '2026-12-30 11:00:00')"
        end
      end
    end
  end
end
