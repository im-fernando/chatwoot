class AddMenuTriageConfigToInboxes < ActiveRecord::Migration[7.1]
  def change
    add_column :inboxes, :menu_triage_config, :jsonb, default: {}, null: false
  end
end
