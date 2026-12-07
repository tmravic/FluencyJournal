require "rails_helper"

RSpec.describe "Start entry button below previous queries", type: :system do
  def create_user
    group = Group.create!(name: "Start entry below #{SecureRandom.hex(4)}")
    User.create!(
      email_address: "start-entry-below-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      original_language: "English",
      learning_language: "Japanese",
      group: group
    )
  end

  it "hides while the form is open and returns after cancel and add entry" do
    user = create_user
    journal = Journal.create!(title: "Lower start", user: user, group: user.group, last_interval: 1)
    journal.entries.create!(content: "Already written")

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button "Sign in"
    expect(page).to have_current_path(root_path)

    visit journal_path(journal)
    page.current_window.resize_to(390, 844)

    expect(page).to have_link("Start entry", count: 2)
    positions = page.evaluate_script(<<~JS)
      ["previous_queries", "start_entry_below", "ai_assistant"].map((id) => {
        const box = document.getElementById(id).getBoundingClientRect()
        return box.top
      })
    JS
    expect(positions[0]).to be < positions[1]
    expect(positions[1]).to be < positions[2]

    within("turbo-frame#start_entry_below") { click_link "Start entry" }

    expect(page).to have_css("turbo-frame#new_entry textarea")
    expect(page).to have_no_link("Start entry")
    expect(page).to have_css("turbo-frame#start_entry_below", visible: :hidden)

    within("turbo-frame#new_entry") { click_link "Cancel" }

    expect(page).to have_no_css("turbo-frame#new_entry textarea")
    expect(page).to have_link("Start entry", count: 2)
    expect(page).to have_css("turbo-frame#start_entry_below a", text: "Start entry")

    within("turbo-frame#start_entry_below") { click_link "Start entry" }
    within("turbo-frame#new_entry") do
      fill_in "Content", with: "Written from the lower button"
      click_button "Add entry"
    end

    expect(page).to have_text("Written from the lower button")
    expect(page).to have_no_css("turbo-frame#new_entry textarea")
    expect(page).to have_link("Start entry", count: 2)
    expect(page).to have_css("turbo-frame#start_entry_below a", text: "Start entry")
  end
end
