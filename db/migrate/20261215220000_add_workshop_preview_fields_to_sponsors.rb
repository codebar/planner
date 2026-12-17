# frozen_string_literal: true

class AddWorkshopPreviewFieldsToSponsors < ActiveRecord::Migration[8.1]
  def change
    # Strong Migrations cannot inspect a bulk change_table block.
    add_column :sponsors, :avatar_upload_id, :uuid # rubocop:disable Rails/BulkChangeTable
    add_column :sponsors, :workshop_preview_key, :text
  end
end
