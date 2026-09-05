class CreateTimelineEvents < ActiveRecord::Migration[7.2]
  def change
    create_table :timeline_events, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :title, null: false
      t.date :occurred_on, null: false
      t.text :description
      t.timestamps
    end

    add_index :timeline_events, [ :family_id, :occurred_on ]
  end
end
