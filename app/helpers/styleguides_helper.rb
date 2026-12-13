module StyleguidesHelper
  def sample_leaving_the_page_unfocused(&)
    @first_field_to_fix_marked = true
    capture(&)
  end
end
