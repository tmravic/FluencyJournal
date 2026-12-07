require "rails_helper"

RSpec.describe "Listen on an AI query", type: :system do
  it "puts Listen in each response button bar" do
    group = Group.create!(name: "Query listen #{SecureRandom.hex(4)}")
    user = User.create!(
      email_address: "query-listen-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      original_language: "English",
      learning_language: "Japanese",
      group: group
    )
    journal = Journal.create!(title: "Query listen", user: user, group: group, last_interval: 1)
    prompt = EntryPrompt.create!(
      raw_prompt: "entry",
      ai_model: Prompt::DEFAULT_MODEL,
      uuid: SecureRandom.uuid,
      sent_role_prompt: "role"
    )
    ai_query = AiQuery.create!(journal: journal, prompt: prompt, raw_response: "{}")
    corrected = ai_query.ai_outputs.create!(identifier: "corrected_text", content: "訂正された文です。", made_note: false)
    change = ai_query.ai_outputs.create!(identifier: "1", content: "直したところです。", made_note: false)

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button "Sign in"
    expect(page).to have_current_path(root_path)

    visit journal_ai_query_path(journal, ai_query)
    expect(page).to have_current_path(journal_ai_query_path(journal, ai_query))

    bars = all(".change__title")
    expect(bars.size).to eq(2)
    expect(bars[0]).to have_button("Listen")
    expect(bars[0].find_button("Listen")["data-tts-url-value"]).to eq(speak_ai_output_path(corrected))
    expect(bars[1]).to have_button("Listen")
    expect(bars[1].find_button("Listen")["data-tts-url-value"]).to eq(speak_ai_output_path(change))
    expect(bars[0].text.index("Listen")).to be < bars[0].text.index("Delete")
    expect(bars[1].text.index("Listen")).to be < bars[1].text.index("Delete")
  end
end
