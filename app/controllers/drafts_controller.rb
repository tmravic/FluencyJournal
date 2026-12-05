class DraftsController < ApplicationController
  include JournalScoped

  # POST /journals/:journal_id/drafts
  # Drop an empty rewrite left open. Keep the draft so this click reopens it.
  def create
    @journal.discard_empty_rewrites!(keep_draft: true)
    @journal.rewrites.reset
    @rewrite = @journal.writing_draft
    @source_tag = SourceTag::AI_ASSISTANT

    respond_to do |format|
      format.turbo_stream { render template: "rewrites/create" }
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  # GET /journals/:journal_id/drafts/:id
  def show
    @rewrite = find_draft
    @source_tag = SourceTag::AI_ASSISTANT

    respond_to do |format|
      format.turbo_stream { render template: "rewrites/create" }
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  # GET /journals/:journal_id/drafts/:id/reference
  # Preview this draft in the compare frame. The empty child stays the one
  # new lines are saved on. Opening that empty child is the normal screen.
  def reference
    clicked = find_draft
    writing = @journal.empty_writing_child

    if writing.nil? || writing == clicked
      @rewrite = clicked
      @source_tag = SourceTag::AI_ASSISTANT

      respond_to do |format|
        format.turbo_stream { render template: "rewrites/create" }
        format.html { redirect_to journal_path(@journal), status: :see_other }
      end
    else
      @compared = clicked
      @writing_rewrite = writing
      @reference = clicked

      respond_to do |format|
        format.turbo_stream { render template: "rewrites/reference" }
        format.html { redirect_to journal_path(@journal), status: :see_other }
      end
    end
  end

  private

  def find_draft
    Draft.where(source_journal_id: @journal.id).find(params[:id])
  end
end
