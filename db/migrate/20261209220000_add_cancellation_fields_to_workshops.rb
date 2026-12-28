class AddCancellationFieldsToWorkshops < ActiveRecord::Migration[8.1]
  def change
    add_column :workshops, :cancelled_at, :datetime
    add_column :workshops, :cancelled_by_id, :integer
    add_column :workshops, :cancellation_reason, :text

    safety_assured do
      add_foreign_key :workshops, :members, column: :cancelled_by_id, on_delete: :nullify
    end
  end
end
