require "rails_helper"

RSpec.describe "Rewrite references", type: :request do
  def sign_in(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
  end

  def create_user(label)
    group = Group.create!(name: "Rewrite reference #{label} #{SecureRandom.hex(4)}")
    User.create!(
      email_address: "rewrite-reference-#{label}-#{SecureRandom.hex(4)}@example.com",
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

  def signed_in_parent(label)
    user = create_user(label)
    parent = create_journal(user, "Source")
    parent.entries.create!(content: "Parent line")
    sign_in(user)
    parent
  end

  # A reference URL starts with the rewrite URL, so the closing quote has to
  # be part of the match.
  def href(path)
    %(href="#{path}")
  end

  def link_tags(body)
    body.scan(/<a\b[^>]*>/)
  end

  def link_tag(body, path)
    link_tags(body).find { |tag| tag.include?(href(path)) }
  end

  def selected_reference_chip(body, parent)
    link_tags(body).find { |tag|
      tag.include?(href(parent_reference_journal_rewrites_path(parent))) &&
        tag.include?('aria-current="true"') &&
        tag.include?("btn btn--secondary")
    }
  end

  it "points older chips at a reference while an empty rewrite is open" do
    parent = signed_in_parent("open")
    older = start_rewrite(parent)
    older.entries.create!(content: "Older line")
    second = start_rewrite(parent)
    second.entries.create!(content: "Second older line")

    empty = nil
    expect { empty = start_rewrite(parent) }.to change(Journal, :count).by(1)

    expect(empty.entries).to be_empty
    expect(empty.source_journal).to eq(parent)
    expect(older.title).to eq(Journal.rewrite_title(parent.title, 1))
    expect(second.title).to eq(Journal.rewrite_title(parent.title, 2))

    [ older, second ].each do |rewrite|
      chip = link_tag(response.body, reference_journal_rewrite_path(parent, rewrite))
      expect(chip).to be_present
      expect(chip).to include('data-turbo-stream="true"')
      expect(response.body).not_to include(href(journal_rewrite_path(parent, rewrite)))
    end

    empty_chip = link_tag(response.body, parent_reference_journal_rewrites_path(parent))
    expect(empty_chip).to be_present
    expect(empty_chip).to include('data-turbo-stream="true"')
    expect(response.body).not_to include(href(journal_rewrite_path(parent, empty)))
  end

  it "shows the chosen older rewrite in compare results and can swap to the other" do
    parent = signed_in_parent("swap")
    first = start_rewrite(parent)
    first.entries.create!(content: "Older line")
    second = start_rewrite(parent)
    second.entries.create!(content: "Second older line")
    empty = start_rewrite(parent)
    first_entry = first.entries.sole
    second_entry = second.entries.sole

    get reference_journal_rewrite_path(parent, first), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('target="compare_results"')
    expect(response.body).to include("Older line")
    expect(response.body).to include(first.title)
    expect(response.body).not_to include("Second older line")
    expect(response.body).not_to include(second.title)
    expect(response.body).not_to include(edit_journal_entry_path(first, first_entry))
    expect(response.body).not_to include('target="start_entry_button"')
    expect(response.body).not_to include(new_journal_entry_path(first))
    expect(Journal.exists?(empty.id)).to be(true)
    expect(selected_reference_chip(response.body, parent)).to be_present
    expect(selected_reference_chip(response.body, parent)).not_to include("btn--light")
    expect(response.body).not_to include(href(reference_journal_rewrite_path(parent, first)))

    other = link_tag(response.body, reference_journal_rewrite_path(parent, second))
    expect(other).to be_present
    expect(other).to include('data-turbo-stream="true"')

    get reference_journal_rewrite_path(parent, second), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('target="compare_results"')
    expect(response.body).to include("Second older line")
    expect(response.body).to include(second.title)
    expect(response.body).not_to include("Older line")
    expect(response.body).not_to include(first.title)
    expect(response.body).not_to include(edit_journal_entry_path(second, second_entry))
    expect(response.body).not_to include('target="start_entry_button"')
    expect(response.body).not_to include(new_journal_entry_path(second))
    expect(Journal.exists?(empty.id)).to be(true)
    expect(selected_reference_chip(response.body, parent)).to be_present
    expect(response.body).not_to include(href(reference_journal_rewrite_path(parent, second)))

    first_chip = link_tag(response.body, reference_journal_rewrite_path(parent, first))
    expect(first_chip).to be_present
    expect(first_chip).to include('data-turbo-stream="true"')
  end

  it "restores the parent text and light chips for the older rewrites" do
    parent = signed_in_parent("parent")
    first = start_rewrite(parent)
    first.entries.create!(content: "Older line")
    second = start_rewrite(parent)
    second.entries.create!(content: "Second older line")
    empty = start_rewrite(parent)
    get reference_journal_rewrite_path(parent, first), headers: turbo_stream_headers

    get parent_reference_journal_rewrites_path(parent), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('target="compare_results"')
    expect(response.body).to include("Parent line")
    expect(response.body).to include(parent.title)
    expect(response.body).not_to include("Older line")
    expect(response.body).not_to include("Second older line")
    expect(response.body).not_to include(first.title)
    expect(response.body).not_to include(second.title)
    expect(Journal.exists?(empty.id)).to be(true)

    [ first, second ].each do |rewrite|
      chip = link_tag(response.body, reference_journal_rewrite_path(parent, rewrite))
      expect(chip).to be_present
      expect(chip).to include("btn btn--light")
      expect(chip).to include('data-turbo-stream="true"')
      expect(chip).not_to include("btn--secondary")
      expect(chip).not_to include('aria-current="true"')
    end
  end

  it "keeps rewrite links when the open rewrite already has a line" do
    parent = signed_in_parent("filled")
    first = start_rewrite(parent)
    first.entries.create!(content: "Older line")
    second = start_rewrite(parent)
    second.entries.create!(content: "Second older line")

    get journal_rewrite_path(parent, second), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    [ first, second ].each do |rewrite|
      chip = link_tag(response.body, journal_rewrite_path(parent, rewrite))
      expect(chip).to be_present
      expect(chip).to include('data-turbo-stream="true"')
      expect(response.body).not_to include(reference_journal_rewrite_path(parent, rewrite))
    end
    expect(response.body).not_to include(parent_reference_journal_rewrites_path(parent))
  end

  it "uses rewrite links again after the empty rewrite gains a line" do
    parent = signed_in_parent("line")
    older = start_rewrite(parent)
    older.entries.create!(content: "Older line")
    empty = start_rewrite(parent)
    expect(response.body).not_to include(href(journal_rewrite_path(parent, older)))
    empty.entries.create!(content: "Second older line")

    get journal_rewrite_path(parent, empty), headers: turbo_stream_headers

    expect(response).to have_http_status(:ok)
    [ older, empty ].each do |rewrite|
      chip = link_tag(response.body, journal_rewrite_path(parent, rewrite))
      expect(chip).to be_present
      expect(chip).to include('data-turbo-stream="true"')
      expect(response.body).not_to include(reference_journal_rewrite_path(parent, rewrite))
    end
    expect(response.body).not_to include(parent_reference_journal_rewrites_path(parent))
  end
end
