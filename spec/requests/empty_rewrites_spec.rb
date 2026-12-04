require "rails_helper"

RSpec.describe "Empty rewrites", type: :request do
  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
  end

  def create_user(label)
    group = Group.create!(name: "Empty rewrite #{label} #{SecureRandom.hex(4)}")
    User.create!(
      email_address: "empty-rewrite-#{label}-#{SecureRandom.hex(4)}@example.com",
      password: "password",
      original_language: "English",
      learning_language: "Japanese",
      group: group
    )
  end

  def create_journal(user, title)
    Journal.create!(title: title, user: user, group: user.group, last_interval: 1)
  end

  def turbo_stream_headers
    { "Accept" => "text/vnd.turbo-stream.html" }
  end

  def start_rewrite(journal)
    post journal_rewrites_path(journal), headers: turbo_stream_headers
    journal.rewrites.order(:id).last
  end

  it "does not open a second rewrite that has no lines" do
    user = create_user("once")
    journal = create_journal(user, "Once")
    sign_in(user)

    first = start_rewrite(journal)

    expect { start_rewrite(journal) }.not_to change(Journal, :count)
    expect(journal.rewrites.reload).to contain_exactly(first)
    expect(response.body.scan(parent_reference_journal_rewrites_path(journal)).size).to eq(1)
  end

  it "drops an empty rewrite when the journal is opened or refreshed" do
    user = create_user("show")
    journal = create_journal(user, "Show")
    sign_in(user)
    rewrite = start_rewrite(journal)

    get journal_path(journal)

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(response.body).not_to include(journal_rewrite_path(journal, rewrite))
    expect(response.body).to include('name="turbo-cache-control" content="no-cache"')
    expect(response.body).to include('name="turbo-prefetch" content="false"')
  end

  it "drops an empty rewrite on the home page, today's journals, and all journals" do
    user = create_user("lists")
    journal = create_journal(user, "Lists")
    sign_in(user)

    rewrite = start_rewrite(journal)
    get root_path
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(response.body).to include('name="turbo-prefetch" content="false"')

    rewrite = start_rewrite(journal)
    get journals_path
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(response.body).to include('name="turbo-prefetch" content="false"')

    rewrite = start_rewrite(journal)
    get all_journals_path
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(response.body).to include('name="turbo-prefetch" content="false"')
  end

  it "drops an empty rewrite when today's or all journals replaces the open journal" do
    user = create_user("stream")
    journal = create_journal(user, "Stream")
    sign_in(user)

    rewrite = start_rewrite(journal)
    get journals_path, headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(false)

    rewrite = start_rewrite(journal)
    get all_journals_path, headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(false)
  end

  it "drops an empty rewrite when another journal is opened" do
    user = create_user("other")
    journal = create_journal(user, "First")
    other = create_journal(user, "Second")
    sign_in(user)
    rewrite = start_rewrite(journal)

    get journal_path(other)

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(journal.rewrites.reload).to be_empty
  end

  it "drops every empty rewrite left on the journal" do
    user = create_user("pile")
    journal = create_journal(user, "Pile")
    sign_in(user)
    first = journal.rewrites.create!(title: "Pile (1)", user: user, group: user.group)
    second = journal.rewrites.create!(title: "Pile (2)", user: user, group: user.group)

    get journal_path(journal)

    expect(Journal.exists?(first.id)).to be(false)
    expect(Journal.exists?(second.id)).to be(false)
    expect(response.body).not_to include(journal_rewrite_path(journal, first))
    expect(response.body).not_to include(journal_rewrite_path(journal, second))
  end

  it "keeps a rewrite that already has a line" do
    user = create_user("kept")
    journal = create_journal(user, "Kept")
    sign_in(user)
    rewrite = start_rewrite(journal)
    rewrite.entries.create!(content: "Kept line")

    get journal_path(journal)
    expect(journal.rewrites.reload).to contain_exactly(rewrite)

    get journals_path
    expect(journal.rewrites.reload).to contain_exactly(rewrite)

    get root_path
    expect(journal.rewrites.reload).to contain_exactly(rewrite)
  end

  it "keeps the empty rewrite while its screen is still open" do
    user = create_user("open")
    journal = create_journal(user, "Open")
    sign_in(user)
    rewrite = start_rewrite(journal)

    get new_journal_entry_path(rewrite), headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(true)

    get journal_rewrite_path(journal, rewrite), headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(true)

    get open_ai_assistant_journal_path(rewrite), headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(true)

    get journal_path(rewrite, cancel: true), headers: turbo_stream_headers
    expect(Journal.exists?(rewrite.id)).to be(true)
  end

  it "keeps the empty rewrite when notes are closed on the same page" do
    user = create_user("notes")
    journal = create_journal(user, "Notes")
    sign_in(user)
    rewrite = start_rewrite(journal)

    get journals_path(close_notes: true), headers: { "Turbo-Frame" => "notes_box" }

    expect(Journal.exists?(rewrite.id)).to be(true)
  end

  it "keeps the empty rewrite when the next page is only prefetched" do
    user = create_user("prefetch")
    journal = create_journal(user, "Prefetch")
    sign_in(user)
    rewrite = start_rewrite(journal)

    get journals_path, headers: { "X-Sec-Purpose" => "prefetch" }

    expect(Journal.exists?(rewrite.id)).to be(true)
  end

  it "does not drop another user's empty rewrite" do
    owner = create_user("owner")
    visitor = create_user("visitor")
    journal = create_journal(owner, "Theirs")
    rewrite = journal.rewrites.create!(title: "Theirs (1)", user: owner, group: owner.group)
    sign_in(visitor)

    get journals_path

    expect(Journal.exists?(rewrite.id)).to be(true)
  end
end
