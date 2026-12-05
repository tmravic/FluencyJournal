require "rails_helper"

RSpec.describe Draft, type: :model do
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

  it "keeps one draft and leaves it out of rewrites" do
    expect(Draft < Journal).to be(true)
    expect(Rewrite < Journal).to be(true)
    expect(Draft < Rewrite).not_to be(true)

    draft_association = Journal.reflect_on_association(:draft)
    expect(draft_association.macro).to eq(:has_one)
    expect(draft_association.klass).to eq(Draft)
    expect(draft_association.foreign_key).to eq("source_journal_id")

    rewrites_association = Journal.reflect_on_association(:rewrites)
    expect(rewrites_association.macro).to eq(:has_many)
    expect(rewrites_association.klass).to eq(Rewrite)
    expect(rewrites_association.foreign_key).to eq("source_journal_id")

    user = create_user("one")
    journal = Journal.create!(title: "Birthday", user: user, group: user.group, last_interval: 1)

    draft = journal.writing_draft
    expect(journal.writing_draft).to eq(draft)
    expect(journal.draft).to eq(draft)
    expect(draft.source_journal).to eq(journal)
    expect(draft.reload.type).to eq("Draft")
    expect(draft).to be_a(Draft)
    expect(draft.rewrite?).to be(true)
    expect(journal.rewrite?).to be(false)
    expect(journal.rewrites.reload).not_to include(draft)

    draft.entries.create!(content: "A line")
    expect(journal.writing_draft).to eq(draft)

    other = Journal.create!(title: "Direct", user: user, group: user.group, last_interval: 1)
    created = other.create_draft!(title: "Direct (Draft)", user: user, group: user.group)
    expect(created.reload.type).to eq("Draft")
    expect(created).to be_a(Draft)
    expect(created.source_journal).to eq(other)
    expect(other.draft).to eq(created)
    expect(other.rewrites.reload).not_to include(created)

    rewrite = journal.writing_rewrite
    expect(rewrite.reload.type).to eq("Rewrite")
    expect(rewrite).to be_a(Rewrite)
    expect(rewrite.rewrite?).to be(true)
    expect(journal.rewrites.reload).to contain_exactly(rewrite)
    expect(journal.draft.reload).to eq(draft)
  end

  it "names a draft with the parent title and the next free number" do
    user = create_user("title")
    other = create_user("other-title")
    # Another user's matching title does not use up this user's "(Draft)".
    Journal.create!(title: "Birthday (Draft)", user: other, group: other.group, last_interval: 1)

    journal = Journal.create!(title: "Birthday", user: user, group: user.group, last_interval: 1)
    draft = journal.writing_draft

    expect(draft.title).to eq("Birthday (Draft)")
    expect(draft).to be_a(Draft)

    taken = Journal.create!(title: "Trip", user: user, group: user.group, last_interval: 1)
    Journal.create!(title: "Trip (Draft)", user: user, group: user.group, last_interval: 1)
    Journal.create!(title: "Trip (Draft 2)", user: user, group: user.group, last_interval: 1)

    numbered = taken.writing_draft

    expect(numbered.title).to eq("Trip (Draft 3)")
    expect(numbered).to be_a(Draft)
    expect(taken.draft).to eq(numbered)
    expect(taken.rewrites).not_to include(numbered)
  end

  it "keeps a draft title within the title limit" do
    user = create_user("long")
    journal = Journal.create!(
      title: "あ" * Journal::MAX_TITLE_LENGTH,
      user: user,
      group: user.group,
      last_interval: 1
    )

    draft = journal.writing_draft

    expect(draft.title.length).to be <= Journal::MAX_TITLE_LENGTH
    expect(draft.title).to end_with(" (Draft)")

    taken = draft.title
    draft.destroy!
    Journal.create!(title: taken, user: user, group: user.group, last_interval: 1)

    numbered = journal.reload.writing_draft

    expect(numbered).not_to eq(draft)
    expect(numbered).to be_a(Draft)
    expect(numbered.title).not_to eq(taken)
    expect(numbered.title).to end_with(" (Draft 2)")
    expect(numbered.title.length).to be <= Journal::MAX_TITLE_LENGTH
  end
end
