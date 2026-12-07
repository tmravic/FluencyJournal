require "rails_helper"

RSpec.describe "Start entry button below previous queries", type: :request do
  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
  end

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

  def create_journal(user)
    journal = Journal.create!(title: "Below button", user: user, group: user.group, last_interval: 1)
    journal.entries.create!(content: "One line")
    journal
  end

  def turbo_stream_headers
    { "Accept" => "text/vnd.turbo-stream.html" }
  end

  def stream_template(body, target)
    body[/turbo-stream action="update" target="#{Regexp.escape(target)}"><template>(.*?)<\/template>/m, 1]
  end

  def stream_free_button(body)
    body[/id="start_entry_below"[^>]*>(.*?)<\/turbo-frame>/m, 1]
  end

  it "renders the button between previous queries and the assistant" do
    user = create_user
    journal = create_journal(user)
    sign_in(user)

    get journal_path(journal)

    expect(response).to have_http_status(:ok)
    queries_at = response.body.index('id="previous_queries"')
    button_at = response.body.index('id="start_entry_below"')
    assistant_at = response.body.index('id="ai_assistant"')
    expect(queries_at).to be_present
    expect(button_at).to be > queries_at
    expect(assistant_at).to be > button_at
    expect(response.body).to include('class="start-entry-below"')
    expect(stream_free_button(response.body)).to include(new_journal_entry_path(journal))
    expect(stream_free_button(response.body)).to include(I18n.t("entry.start_entry"))
    expect(stream_free_button(response.body)).to include('data-turbo-frame="new_entry"')
    expect(stream_free_button(response.body)).to include('data-scroll-target-value="new_entry"')
  end

  it "hides the button while the new entry form is open and brings it back on cancel" do
    user = create_user
    journal = create_journal(user)
    sign_in(user)

    get new_journal_entry_path(journal), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    below = stream_template(response.body, "start_entry_below")
    expect(below).not_to be_nil
    expect(below).not_to include(I18n.t("entry.start_entry"))
    expect(stream_template(response.body, "new_entry")).to include('name="entry[content]"')

    get journal_path(journal, cancel: true), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    restored = stream_template(response.body, "start_entry_below")
    expect(restored).to include(new_journal_entry_path(journal))
    expect(restored).to include(I18n.t("entry.start_entry"))
    expect(stream_template(response.body, "new_entry")).not_to include('name="entry[content]"')
  end

  it "brings the button back after the entry is added" do
    user = create_user
    journal = create_journal(user)
    sign_in(user)

    post journal_entries_path(journal),
         params: { entry: { content: "A new line" } },
         headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    restored = stream_template(response.body, "start_entry_below")
    expect(restored).to include(new_journal_entry_path(journal))
    expect(restored).to include(I18n.t("entry.start_entry"))
    expect(stream_template(response.body, "new_entry")).not_to include('name="entry[content]"')
  end

  it "points the button at an open rewrite and hides it while reading" do
    user = create_user
    journal = create_journal(user)
    sign_in(user)

    post journal_rewrites_path(journal), headers: turbo_stream_headers

    rewrite = journal.rewrites.sole
    opened = stream_template(response.body, "start_entry_below")
    expect(opened).to include(new_journal_entry_path(rewrite))
    expect(opened).not_to include(new_journal_entry_path(journal))

    get reading_mode_journal_path(journal, reading_mode: true), headers: turbo_stream_headers

    hidden = stream_template(response.body, "start_entry_below")
    expect(hidden).not_to be_nil
    expect(hidden).not_to include(I18n.t("entry.start_entry"))

    get reading_mode_journal_path(journal, reading_mode: false), headers: turbo_stream_headers

    restored = stream_template(response.body, "start_entry_below")
    expect(restored).to include(new_journal_entry_path(journal))
  end
end
