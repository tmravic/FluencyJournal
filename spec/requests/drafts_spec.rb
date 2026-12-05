require "rails_helper"

RSpec.describe "Drafts", type: :request do
  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
  end

  def create_user(label)
    group = Group.create!(name: "Draft #{label} #{SecureRandom.hex(4)}")
    User.create!(
      email_address: "draft-#{label}-#{SecureRandom.hex(4)}@example.com",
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

  def start_draft(journal)
    post journal_drafts_path(journal), headers: turbo_stream_headers
    journal.reload.draft
  end

  def start_rewrite(journal)
    post journal_rewrites_path(journal), headers: turbo_stream_headers
    journal.rewrites.order(:id).last
  end

  def signed_in_parent(label)
    user = create_user(label)
    parent = create_journal(user, "Source")
    parent.entries.create!(content: "Parent line")
    sign_in(user)
    parent
  end

  # A reference URL starts with the show URL, and a collection path starts
  # the member path, so the closing quote has to be part of the match.
  def href(path)
    %(href="#{path}")
  end

  def form_action(path)
    %(action="#{path}")
  end

  def link_tags(body)
    body.scan(/<a\b[^>]*>/)
  end

  def link_tag(body, path)
    link_tags(body).find { |tag| tag.include?(href(path)) }
  end

  def anchors(body)
    body.scan(/<a\b[^>]*>.*?<\/a>/m)
  end

  def anchor_with_text(body, path, text)
    anchors(body).find { |tag|
      tag.include?(href(path)) &&
        tag.match?(%r{>\s*#{Regexp.escape(text)}\s*</a>}m)
    }
  end

  def selected_draft_chip(body, parent)
    anchors(body).find { |tag|
      tag.include?(href(parent_reference_journal_rewrites_path(parent))) &&
        tag.include?('aria-current="true"') &&
        tag.include?("btn btn--secondary") &&
        tag.match?(%r{>\s*#{Regexp.escape(I18n.t("journal.draft_short"))}\s*</a>}m)
    }
  end

  def recognized_get(path)
    Rails.application.routes.recognize_path(path, method: :get)
  rescue ActionController::RoutingError
    nil
  end

  it "shows the Draft button on the journal" do
    parent = signed_in_parent("button")

    get journal_path(parent)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(%(id="draft_button"))
    expect(response.body).to include(form_action(journal_drafts_path(parent)))
    expect(response.body).to include(I18n.t("journal.actions.draft"))
  end

  it "opens the draft on the rewrite screen" do
    parent = signed_in_parent("screen")
    draft = nil

    expect { draft = start_draft(parent) }.to change(Journal, :count).by(1)

    expect(draft).to be_a(Draft)
    expect(draft.type).to eq("Draft")
    expect(draft.source_journal).to eq(parent)
    expect(parent.rewrites.reload).not_to include(draft)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(new_journal_entry_path(draft))
    expect(response.body).to include(I18n.t("entry.start_entry"))
    expect(response.body).not_to include(new_journal_entry_path(parent))
    expect(response.body).to include('id="compare_results"')
    expect(response.body).to include("Parent line")
    expect(response.body).to include(parent.title)
    expect(response.body).not_to include(draft.title)
    expect(link_tag(response.body, original_journal_rewrites_path(parent))).to be_present
    expect(response.body).to include(I18n.t("entry.back_to_journal"))
    expect(response.body).not_to include(form_action(journal_drafts_path(parent)))
    expect(response.body).not_to include(form_action(journal_rewrites_path(parent)))
    expect(response.body).to include(%(target="draft_button"))

    get journal_draft_path(parent, draft), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(draft.id)).to be(true)
    expect(response.body).to include(new_journal_entry_path(draft))
    expect(response.body).to include(I18n.t("entry.start_entry"))
    expect(response.body).to include('id="compare_results"')
    expect(response.body).to include("Parent line")
    expect(response.body).not_to include(draft.title)
    expect(link_tag(response.body, original_journal_rewrites_path(parent))).to be_present
    expect(response.body).to include(I18n.t("entry.back_to_journal"))
    expect(response.body).to include(%(target="draft_button"))
    expect(response.body).not_to include(form_action(journal_drafts_path(parent)))
  end

  it "points the open draft's D chip at the parent text" do
    parent = signed_in_parent("chip")
    draft = start_draft(parent)
    chip = anchor_with_text(
      response.body,
      parent_reference_journal_rewrites_path(parent),
      I18n.t("journal.draft_short")
    )

    expect(chip).to be_present
    expect(chip).to include("btn btn--draft")
    expect(chip).to include('data-turbo-stream="true"')
    expect(response.body).not_to include(href(journal_draft_path(parent, draft)))
    expect(response.body).not_to include(href(reference_journal_draft_path(parent, draft)))
    expect(response.body.scan(href(parent_reference_journal_rewrites_path(parent))).size).to eq(1)
  end

  it "previews the draft in compare results while an empty rewrite is open" do
    parent = signed_in_parent("preview-draft")
    draft = start_draft(parent)
    draft_entry = draft.entries.create!(content: "Draft line")
    empty = start_rewrite(parent)

    expect(Journal.exists?(draft.id)).to be(true)
    expect(empty).to be_a(Rewrite)
    expect(empty.entries).to be_empty
    expect(draft.title).to end_with(" (Draft)")

    get reference_journal_draft_path(parent, draft), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('target="compare_results"')
    expect(response.body).to include("Draft line")
    expect(response.body).to include(draft.title)
    expect(response.body).not_to include("Parent line")
    expect(response.body).not_to include(new_journal_entry_path(draft))
    expect(response.body).not_to include('target="start_entry_button"')
    expect(response.body).not_to include(edit_journal_entry_path(draft, draft_entry))
    expect(Journal.exists?(empty.id)).to be(true)
    expect(response.body).not_to include(href(journal_rewrite_path(parent, empty)))
    expect(response.body).not_to include(href(journal_draft_path(parent, draft)))

    chip = selected_draft_chip(response.body, parent)
    expect(chip).to be_present
    expect(chip).to include('data-turbo-stream="true"')
    expect(chip).not_to include("btn--light")
    expect(response.body).not_to include(href(reference_journal_draft_path(parent, draft)))
  end

  it "previews an older rewrite while an empty draft is open" do
    parent = signed_in_parent("preview-rewrite")
    older = start_rewrite(parent)
    older.entries.create!(content: "Older line")
    older_entry = older.entries.sole
    draft = start_draft(parent)
    older_chip = link_tag(response.body, reference_journal_rewrite_path(parent, older))
    draft_chip = anchor_with_text(
      response.body,
      parent_reference_journal_rewrites_path(parent),
      I18n.t("journal.draft_short")
    )

    expect(Journal.exists?(older.id)).to be(true)
    expect(draft.entries).to be_empty
    expect(older_chip).to be_present
    expect(older_chip).to include('data-turbo-stream="true"')
    expect(response.body).not_to include(href(journal_rewrite_path(parent, older)))
    expect(draft_chip).to be_present
    expect(draft_chip).to include('data-turbo-stream="true"')
    expect(response.body).not_to include(href(journal_draft_path(parent, draft)))

    get reference_journal_rewrite_path(parent, older), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('target="compare_results"')
    expect(response.body).to include("Older line")
    expect(response.body).to include(older.title)
    expect(response.body).not_to include("Parent line")
    expect(response.body).not_to include(new_journal_entry_path(older))
    expect(response.body).not_to include('target="start_entry_button"')
    expect(response.body).not_to include(edit_journal_entry_path(older, older_entry))
    expect(Journal.exists?(draft.id)).to be(true)
    expect(draft.reload.entries).to be_empty
    expect(response.body).not_to include(href(journal_rewrite_path(parent, older)))
    expect(response.body).not_to include(href(journal_draft_path(parent, draft)))
    expect(response.body).not_to include(href(reference_journal_rewrite_path(parent, older)))

    selected = anchor_with_text(
      response.body,
      parent_reference_journal_rewrites_path(parent),
      I18n.t("journal.rewrite_short")
    )
    expect(selected).to be_present
    expect(selected).to include('aria-current="true"')
    expect(selected).to include("btn btn--secondary")
    expect(selected).not_to include("btn--light")

    still_draft = anchor_with_text(
      response.body,
      parent_reference_journal_rewrites_path(parent),
      I18n.t("journal.draft_short")
    )
    expect(still_draft).to be_present
    expect(still_draft).to include("btn btn--draft")
    expect(still_draft).not_to include('aria-current="true"')
  end

  it "reopens the same draft instead of a second row" do
    parent = signed_in_parent("reopen")
    first = start_draft(parent)
    second = nil

    expect { second = start_draft(parent) }.not_to change(Journal, :count)
    expect(second).to eq(first)
    expect(parent.reload.draft).to eq(first)
    expect(parent.rewrites).to be_empty
    expect(response.body.scan(href(parent_reference_journal_rewrites_path(parent))).size).to eq(1)
  end

  it "drops an empty draft when Rewrite is clicked" do
    parent = signed_in_parent("rewrite-click")
    draft = start_draft(parent)

    expect {
      post journal_rewrites_path(parent), headers: turbo_stream_headers
    }.not_to change(Journal, :count)

    expect(Journal.exists?(draft.id)).to be(false)
    expect(parent.reload.draft).to be_nil
    rewrite = parent.rewrites.order(:id).last
    expect(rewrite).to be_a(Rewrite)
    expect(rewrite.type).to eq("Rewrite")
    expect(rewrite.entries).to be_empty
    expect(response.body).to include(new_journal_entry_path(rewrite))
    expect(response.body).not_to include(new_journal_entry_path(draft))
    expect(response.body).to include("Parent line")
    expect(link_tag(response.body, original_journal_rewrites_path(parent))).to be_present
  end

  it "drops an empty draft and an empty rewrite on Back to journal" do
    parent = signed_in_parent("back")
    draft = start_draft(parent)
    rewrite = parent.rewrites.create!(
      title: "Source (1)",
      user: parent.user,
      group: parent.group
    )

    get original_journal_rewrites_path(parent), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(draft.id)).to be(false)
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(response.body).to include("Parent line")
    expect(response.body).to include(new_journal_entry_path(parent))
    expect(response.body).to include(form_action(journal_drafts_path(parent)))
    expect(response.body).to include(I18n.t("journal.actions.draft"))
    expect(response.body).to include(form_action(journal_rewrites_path(parent)))
    expect(response.body).to include(I18n.t("journal.actions.rewrite"))
    expect(response.body).not_to include(original_journal_rewrites_path(parent))
  end

  it "keeps a draft that already has a line" do
    parent = signed_in_parent("kept")
    draft = start_draft(parent)
    draft.entries.create!(content: "Kept line")

    expect {
      post journal_rewrites_path(parent), headers: turbo_stream_headers
    }.to change(Journal, :count).by(1)

    expect(Journal.exists?(draft.id)).to be(true)
    expect(parent.reload.draft).to eq(draft)
    rewrite = parent.rewrites.order(:id).last
    expect(rewrite.entries).to be_empty

    get original_journal_rewrites_path(parent), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(draft.id)).to be(true)
    expect(Journal.exists?(rewrite.id)).to be(false)
    expect(parent.reload.draft).to eq(draft)
    expect(response.body).to include("Parent line")
    expect(response.body).to include(new_journal_entry_path(parent))
    expect(response.body).not_to include(new_journal_entry_path(rewrite))
    expect(response.body).to include(form_action(journal_drafts_path(parent)))
    expect(response.body).to include(form_action(journal_rewrites_path(parent)))
  end

  it "uses show links after the draft has a line" do
    parent = signed_in_parent("chips")
    older = start_rewrite(parent)
    older.entries.create!(content: "Older line")
    draft = start_draft(parent)

    expect(response.body).not_to include(href(journal_rewrite_path(parent, older)))
    expect(response.body).not_to include(href(journal_draft_path(parent, draft)))
    draft.entries.create!(content: "Draft line")

    get journal_draft_path(parent, draft), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Draft line")
    expect(response.body).to include("Parent line")
    expect(response.body).to include(new_journal_entry_path(draft))
    expect(response.body).not_to include(new_journal_entry_path(older))
    [ journal_rewrite_path(parent, older), journal_draft_path(parent, draft) ].each do |path|
      chip = link_tag(response.body, path)
      expect(chip).to be_present
      expect(chip).to include('data-turbo-stream="true"')
    end
    expect(response.body).not_to include(reference_journal_rewrite_path(parent, older))
    expect(response.body).not_to include(reference_journal_draft_path(parent, draft))
    expect(response.body).not_to include(parent_reference_journal_rewrites_path(parent))
    expect(link_tag(response.body, journal_draft_path(parent, draft))).to include("btn btn--draft")
    expect(link_tag(response.body, journal_rewrite_path(parent, older))).to include("btn btn--light")
  end

  it "drops an empty draft when another journal is opened" do
    user = create_user("other")
    journal = create_journal(user, "First")
    other = create_journal(user, "Second")
    sign_in(user)
    draft = start_draft(journal)

    get journal_path(other)

    expect(response).to have_http_status(:ok)
    expect(Journal.exists?(draft.id)).to be(false)
    expect(journal.reload.draft).to be_nil
  end

  it "has no drafts#original or drafts#parent_reference" do
    expect(recognized_get("/journals/1/rewrites/original")).to eq(
      controller: "rewrites", action: "original", journal_id: "1"
    )
    expect(recognized_get("/journals/1/rewrites/parent_reference")).to eq(
      controller: "rewrites", action: "parent_reference", journal_id: "1"
    )

    [ "/journals/1/drafts/original", "/journals/1/drafts/parent_reference" ].each do |path|
      recognized = recognized_get(path)
      next if recognized.nil?

      expect(recognized[:action]).not_to eq("original")
      expect(recognized[:action]).not_to eq("parent_reference")
    end
  end
end
