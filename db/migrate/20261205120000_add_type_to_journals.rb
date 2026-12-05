class AddTypeToJournals < ActiveRecord::Migration[8.1]
  def up
    add_column :journals, :type, :string

    execute <<~SQL.squish
      UPDATE journals SET type = 'Rewrite' WHERE source_journal_id IS NOT NULL
    SQL

    add_index :journals, :source_journal_id,
              unique: true,
              where: "type = 'Draft'",
              name: "index_journals_on_one_draft_per_source"
  end

  def down
    remove_index :journals, name: "index_journals_on_one_draft_per_source"
    remove_column :journals, :type
  end
end
