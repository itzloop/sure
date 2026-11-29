class AddCalendarSystemToFamilies < ActiveRecord::Migration[8.1]
  def change
    add_column :families, :calendar_system, :string, default: "gregorian", null: false
    add_check_constraint :families, "calendar_system IN ('gregorian', 'jalali')", name: "chk_families_calendar_system"
  end
end
