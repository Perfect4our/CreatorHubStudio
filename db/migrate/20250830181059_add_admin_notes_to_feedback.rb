class AddAdminNotesToFeedback < ActiveRecord::Migration[8.0]
  def change
    add_column :feedbacks, :admin_notes, :text
  end
end
