require "rails_helper"

RSpec.describe "ai query output", type: :view do
  it "puts Listen on the corrected text and on each change" do
    group = Group.create!(name: "Output listen #{SecureRandom.hex(4)}")
    user = User.create!(
      email_address: "output-listen-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      original_language: "English",
      learning_language: "Japanese",
      group: group
    )
    journal = Journal.create!(title: "Listen", user: user, group: group, last_interval: 1)
    prompt = EntryPrompt.create!(
      raw_prompt: "entry",
      ai_model: Prompt::DEFAULT_MODEL,
      uuid: SecureRandom.uuid,
      sent_role_prompt: "role"
    )
    ai_query = AiQuery.create!(journal: journal, prompt: prompt, raw_response: "{}")
    corrected = ai_query.ai_outputs.create!(identifier: "corrected_text", content: "訂正された文です。", made_note: false)
    change = ai_query.ai_outputs.create!(identifier: "1", content: "直したところです。", made_note: false)

    render partial: "ai_queries/output", locals: {
      corrected_text: "訂正された文です。",
      ai_query_id: ai_query.id,
      source_tag: "ai_assistant",
      user: user
    }

    expect(rendered).to include(speak_ai_output_path(corrected))
    expect(rendered).to include(speak_ai_output_path(change))
    expect(rendered).to include(I18n.t("entry.listen"))
    expect(rendered).to include('data-controller="tts"')
  end
end
