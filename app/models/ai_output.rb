class AiOutput < ApplicationRecord
  include FollowupOrigin

  belongs_to :ai_query
  has_many :followups, as: :origin, dependent: :nullify
  delegate :journal, :change_keyword, to: :ai_query, allow_nil: true

  validates :identifier, presence: true # string
  validates :content, presence: true # text
  validates :made_note, inclusion: { in: [ true, false ] }

  # A line stores its entry position in identifier. corrected_text and
  # assessment keep those identifier strings so existing frame ids stay put.
  enum :role, {
    line: "line",
    corrected_text: "corrected_text",
    assessment: "assessment"
  }, default: "line", validate: true

  before_validation :assign_role_from_identifier

  def line_number
    assign_role_from_identifier
    identifier.to_i if line?
  end

  def followup_journal
    journal
  end

  # The query's journal owner; nil for a note followup's answer (no journal).
  def followup_owner
    ai_query.user
  end

  # Listen reads the learning-language line on the card. A change row stores
  # the whole corrected paragraph and the English note ahead of that line.
  def spoken_text
    if corrected_text?
      ai_query.corrected_text.to_s.strip.presence || content
    elsif assessment? || used_on_a_followup?(change_keyword)
      content
    else
      corrected_fragment.presence || content
    end
  end

  def assemble_content(change_keyword, user)
    assign_role_from_identifier
    parsed = ai_query.parsed_response
    parsed = {} unless parsed.is_a?(Hash)
    corrected_sentence = ai_query.corrected_text if ai_query.corrected_text_key?
    assessment = ai_query.assessment if parsed.key?("assessment")
    abbr = Prompt.explanation_language_code(user) if user
    learning_language = ai_query.prompt&.user_generated_content

    if corrected_text?
      assemble_corrected_text(corrected_sentence, learning_language)

    elsif assessment?
      assemble_assessment(assessment)

    elsif used_on_a_followup?(change_keyword)
      assemble_followup_content(abbr, change_keyword)

    else # When used on an AiOutput
      assemble_ai_output_content(abbr, change_keyword, corrected_sentence)
    end
  end

  # Persists the card when there is something to show and returns true. A
  # blank change line returns nil from assemble_content; saving that would
  # fail the job before the corrected sentence is stored, so nothing is saved
  # and the result is false. (AiQuery#add_assembled_output also drops the
  # unsaved build from its association.)
  def save_assembled_content(change_keyword, user)
    assembled = assemble_content(change_keyword, user)
    return false if assembled.blank?

    self.content = assembled
    save!
  end

  private

  def assign_role_from_identifier
    return unless line?

    self.role = identifier if identifier.in?(%w[corrected_text assessment])
  end

  def assemble_ai_output_content(abbr, change_keyword, corrected_sentence)
    content_first, content_last = ai_query.change_sides(self.identifier, change_keyword)
    return if content_first.blank? && content_last.blank?

    explanation = ai_query.change_explanation(change_keyword, self.identifier, abbr)

    # Ex:
    # お寺でキラキラした10円玉を賽銭箱に投入しました。
    # (Changed the form of the adjective to past tense to match the completed action.)
    # キラキラしてる
    # ↓
    # キラキラした
    "#{corrected_sentence}\n(#{explanation})\n#{content_first}\n↓\n#{content_last}"
  end

  def assemble_followup_content(abbr, change_keyword)
    content = ai_query.change_content(self.identifier, change_keyword)
    return if content.blank?

    explanation = ai_query.change_explanation(change_keyword, self.identifier, abbr)

    # Ex:
    # 願い (ねが)い
    # (The reading for the kanji 願 is ねがい, which means 'wish' or 'request'.)
    "#{content}\n(#{explanation})"
  end

  def assemble_assessment(assessment)
    assessment || ai_query.error_message
  end

  def assemble_corrected_text(corrected_sentence, learning_language)
    return if corrected_sentence.blank?

    # Ex:
    # お寺でキラキラしてる10円玉を賽銭箱に投入しました。
    # ↓
    # お寺でキラキラした10円玉を賽銭箱に投入しました。
    "#{learning_language}\n↓\n#{corrected_sentence}"
  end

  def used_on_a_followup?(change_keyword)
    ai_query.change_content(self.identifier, change_keyword).is_a?(String)
  end

  def corrected_fragment
    ai_query.change_sides(identifier, change_keyword)&.last.to_s.strip.presence
  end
end
