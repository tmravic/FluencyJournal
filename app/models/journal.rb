class Journal < ApplicationRecord
  include SchedulesStudy

  belongs_to :user
  belongs_to :group
  belongs_to :source_journal, class_name: "Journal", optional: true
  has_many :rewrites, class_name: "Rewrite", foreign_key: :source_journal_id, dependent: :destroy
  has_one :draft, class_name: "Draft", foreign_key: :source_journal_id, dependent: :destroy
  has_many :entries, -> { order(:position) }, dependent: :destroy
  has_and_belongs_to_many :notes
  has_many :ai_queries, dependent: :destroy
  has_many :journal_followups, dependent: :destroy

  # Only checked when the title changes, so an existing longer title can
  # still be opened and its journal edited.
  MAX_TITLE_LENGTH = 255

  validates :title, presence: true
  validates :title, length: { maximum: MAX_TITLE_LENGTH }, if: :will_save_change_to_title?
  # A rewrite is named after its parent ("Title (1)"), so this check is for
  # journals the user names. The numbered title keeps the parent saveable.
  validates :title, uniqueness: { scope: :user_id }, unless: :rewrite?

  scope :ordered, -> { order(:next_study_date) }
  scope :alphabetical, -> { reorder(:title) }
  # The journals due for study when due_only, otherwise all of them.
  scope :due_or_all, ->(due_only) { due_only ? next_to_study : all }

  # Preloads the query history shown on the journal page (prompts and their followups).
  scope :with_query_history, -> {
    includes(ai_queries: { prompt: :followup })
  }

  scope :finished_today, -> {
    where(last_studied_at: 24.hours.ago..).order(:last_studied_at)
  }
  # Rewrite rows belong to another journal and are not study cards.
  scope :without_rewrites, -> { where(source_journal_id: nil) }
  # A Rewrite click that was left before any line was saved.
  scope :empty_rewrites, -> { where.not(source_journal_id: nil).where.missing(:entries) }

  # Drop every rewrite this user started and never wrote in.
  def self.discard_empty_rewrites_for(user)
    return unless user

    user.journals.empty_rewrites.destroy_all
  end

  # The signed stream name comes from the array this lambda returns:
  # [journal.group, "journals"].
  # Journal cards are pushed to the group's open journal pages. The Today's
  # and All pages render the card differently (Studied button or next review
  # date), and a broadcast has no page to ask, so each page subscribes to the
  # stream for its own mode and gets the card that page would render.
  CARD_MODES = %i[todays all].freeze

  def self.card_stream(group, mode)
    [ group, "journals", mode.to_s ]
  end

  after_create_commit  :broadcast_cards_created
  after_update_commit  :broadcast_cards_updated
  after_destroy_commit :broadcast_cards_removed

  # "Birthday (1)". The number is the smallest one this user does not already use.
  def self.rewrite_title(base, number)
    suffix = " (#{number})"
    text = base.to_s
    overflow = text.length + suffix.length - MAX_TITLE_LENGTH
    text = text[0, text.length - overflow] if overflow.positive?
    "#{text}#{suffix}"
  end

  # "Birthday (Draft)". Pass a number for "Birthday (Draft 2)".
  def self.draft_title(base, number = nil)
    suffix = number.nil? ? " (Draft)" : " (Draft #{number})"
    text = base.to_s
    overflow = text.length + suffix.length - MAX_TITLE_LENGTH
    text = text[0, text.length - overflow] if overflow.positive?
    "#{text}#{suffix}"
  end

  # The open empty rewrite, or a new child when the last one already has a line.
  # A second Rewrite click must not add another empty R chip.
  def writing_rewrite
    empties = rewrites.where.missing(:entries).order(:id).to_a
    keeper = empties.shift
    empties.each(&:destroy!)
    keeper || rewrites.create!(title: next_rewrite_title, user: user, group: group)
  end

  # The one draft on this parent. A second Draft click reopens it.
  def writing_draft
    draft || create_draft!(title: next_draft_title, user: user, group: group)
  end

  # The empty rewrite, or the draft when that child has no lines.
  def empty_writing_child
    rewrites.where.missing(:entries).order(:id).last ||
      (draft if draft&.entries&.none?)
  end

  def discard_empty_rewrites!(keep_draft: false)
    rewrites.where.missing(:entries).destroy_all
    discard_empty_draft! unless keep_draft
  end

  def discard_empty_draft!
    return if draft.nil? || draft.entries.any?

    draft.destroy!
    association(:draft).reset
  end

  def rewrite?
    source_journal_id.present?
  end

  def entry_at(number)
    entries.find_by(position: number.to_i)
  end

  # Entry texts in position order, e.g. ["今日は雨だった。", "傘を忘れた。"].
  def entry_texts
    entries.pluck(:content)
  end

  # The journal followup that whole-journal followups hang off, created on
  # first use.
  def journal_followup_for_followups!
    JournalFollowup.find_or_create_by!(journal: self)
  end

  # Journals also remember when they were last studied (for "finished
  # today").
  def mark_studied
    self.last_studied_at = Time.current
    super
  end

  # All entries as one text, in entry order.
  def full_text(separator = "\n\n")
    entry_texts.join(separator)
  end

  def char_count
    self.entry_texts.join.length
  end

  def previous_journal(journals)
    previous_in(journals)
  end

  private

  def next_rewrite_title
    number = 1
    loop do
      candidate = self.class.rewrite_title(title, number)
      return candidate unless user.journals.exists?(title: candidate)
      number += 1
    end
  end

  def next_draft_title
    plain = self.class.draft_title(title)
    return plain unless user.journals.exists?(title: plain)

    number = 2
    loop do
      candidate = self.class.draft_title(title, number)
      return candidate unless user.journals.exists?(title: candidate)
      number += 1
    end
  end

  def broadcast_cards_created
    return if rewrite?

    CARD_MODES.each do |mode|
      next unless shown_on?(mode)

      broadcast_append_later_to(*self.class.card_stream(group, mode),
                                target: "journals", partial: "journals/journal",
                                locals: { journal: self, mode: mode })
    end
  end

  def broadcast_cards_updated
    return if rewrite?

    CARD_MODES.each do |mode|
      stream = self.class.card_stream(group, mode)
      if shown_on?(mode)
        broadcast_replace_later_to(*stream, partial: "journals/journal",
                                            locals: { journal: self, mode: mode })
      else
        # Today's journals lists only what is due, so a journal that stopped
        # being due (studied, rescheduled) leaves that page like a reload.
        broadcast_remove_to(*stream)
      end
    end
  end

  def broadcast_cards_removed
    return if rewrite?

    CARD_MODES.each { |mode| broadcast_remove_to(*self.class.card_stream(group, mode)) }
  end

  def shown_on?(mode)
    mode == :all || Journal.next_to_study.exists?(id: id)
  end
end
