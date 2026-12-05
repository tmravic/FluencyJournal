class JournalsController < ApplicationController
  include SpeaksText
  include StudyActions
  include HtmlResponsesOnly
  before_action :set_journal, only: %i[ edit update destroy open_ai_assistant mark_journal_as_studied reading_mode speak change_due_date update_due_date]
  before_action :set_from_all_or_todays, only: %i[ show edit new create mark_journal_as_studied]

  # GET /journals
  def index
    @todays_journals = journals_for("todays")
    @due_today = @todays_journals.count
    @from_all_or_todays = "todays"
    @journals_finished_today = finished_today_titles

    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def all
    @all_journals = journals_for("all")
    @from_all_or_todays = "all"
    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  # GET /journals/1
  def show
    # One query, with what _previous_queries.html.erb needs preloaded.
    @journal = current_group.journals.with_query_history.find(params.expect(:id))
    @cancel = boolean_param(:cancel)
    @entries = @journal.entries.ordered
    @source_tag = SourceTag::AI_ASSISTANT

    respond_to do |format|
      format.html
      format.turbo_stream do
        render "journals/show"
      end
    end
  end

  # GET /journals/new
  def new
    @journal = Journal.new
  end

  # GET /journals/1/edit
  def edit
  end

  # POST /journals
  def create
    @journal = current_group.journals.build(journal_params)
    @journal.user = Current.user

    respond_to do |format|
      if @journal.save
        # flash[:notice] = "..."
        format.html { redirect_to journal_path(@journal), status: :see_other, notice: t("journal.created") }
        format.turbo_stream { flash.now[:notice] = t("journal.created") }
      else
        format.html { render :new, status: :unprocessable_entity }
      end
    end
  end

  # PATCH/PUT /journals/1
  def update
    respond_to do |format|
      if @journal.update(journal_params)
        # flash[:notice] = "..."
        format.html { redirect_to journals_path, status: :see_other, notice: t("journal.updated") }
        format.turbo_stream { flash.now[:notice] = t("journal.updated") }
      else
        format.html { render :edit, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /journals/1
  def destroy
    @journal.destroy!
    @from_all_or_todays = params.dig("from_all_or_todays")
    # The stream checks the list the journal was deleted from for its
    # empty state.
    @all_journals = journals_for("all") if @from_all_or_todays == "all"
    @todays_journals = journals_for("todays") if @from_all_or_todays == "todays"

    respond_to do |format|
      # flash[:notice] = "..."
      format.html { redirect_to journals_path, status: :see_other, notice: t("journal.deleted") }
      format.turbo_stream { flash.now[:notice] = t("journal.deleted") }
    end
  end

  def open_ai_assistant
    @uuid = SecureRandom.uuid

    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def mark_journal_as_studied
    respond_to_mark_studied(@journal, "journal.actions.will_return_html", journal_path(@journal)) do
      @due_today = journals_for("todays").count
      @journals_finished_today = finished_today_titles
    end
  end

  # GET /journals/:id/speak
  def speak
    speak_text(@journal.full_text)
  end

  # GET /journals/:id/reading_mode
  def reading_mode
    @reading_mode = boolean_param(:reading_mode)
    @entries = @journal.entries.ordered
    @source_tag = SourceTag::AI_ASSISTANT

    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  def change_due_date
  end

  def update_due_date
    respond_to_due_date_update(@journal)
  end

  def compare
    @journal = current_group.journals.find(params[:id])
    @todays_filter = boolean_param(:todays)

    if boolean_param(:cancel)
      render html: helpers.turbo_frame_tag("compare"), layout: false
      return
    end

    @selectable_journals = journals_for_compare

    # where(id: []) matches nothing, so no selection compares nothing.
    selected_ids = Array(params[:journal_ids]).compact_blank
    @compared_journals = journals_to_compare(selected_ids)
  end

  private

  def set_journal
    @journal = current_group.journals.find(params.expect(:id))
  end

  # The journal lists, by the from_all_or_todays value the pages pass
  # around.
  JOURNAL_LISTS = { "todays" => :next_to_study, "all" => :ordered }.freeze

  def journals_for(list)
    current_group.journals.without_rewrites.public_send(JOURNAL_LISTS.fetch(list))
  end

  # The parent's draft stays first, including under the Today's filter.
  # The rest of the list is the usual alphabetical journals.
  def journals_for_compare
    others = current_group.journals.without_rewrites
                          .due_or_all(@todays_filter)
                          .alphabetical
                          .where.not(id: @journal.id)
                          .to_a
    draft = compare_draft
    draft ? [ draft, *others ] : others
  end

  def compare_draft
    parent = @journal.rewrite? ? @journal.source_journal : @journal
    draft = parent.draft
    draft unless draft.nil? || draft.id == @journal.id
  end

  def journals_to_compare(selected_ids)
    allowed = current_group.journals.without_rewrites.where(id: selected_ids)
    draft = compare_draft
    if draft && selected_ids.map(&:to_i).include?(draft.id)
      allowed = current_group.journals.where(id: allowed.select(:id)).or(
        current_group.journals.where(id: draft.id)
      )
    end
    allowed.includes(:entries).alphabetical
  end

  # Forms send the list nested under journal; links send it at the top
  # level.
  def set_from_all_or_todays
    @from_all_or_todays =
      params.dig("journal", "from_all_or_todays").presence ||
      params.dig("from_all_or_todays").presence
  end

  def journal_params
    params.expect(journal: [ :title, :content ])
  end

  def finished_today_titles
    current_group.journals.without_rewrites.finished_today.pluck(:title).join(", ")
  end
end
