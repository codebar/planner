class AddCancellationIndexesToWorkshops < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :workshops, :cancelled_at, algorithm: :concurrently
    add_index :workshops, :cancelled_by_id, algorithm: :concurrently
  end
end
