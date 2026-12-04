class RewritesController < ApplicationController
  include JournalScoped

  # POST /journals/:journal_id/rewrite
  def create
    @rewrite = @journal.writing_rewrite
    @journal.rewrites.reset
    prepare_rewrite_screen

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  # GET /journals/:journal_id/rewrites/:id
  def show
    @rewrite = @journal.rewrites.find(params[:id])
    prepare_rewrite_screen

    respond_to do |format|
      format.turbo_stream { render :create }
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  # GET /journals/:journal_id/rewrites/:id/reference
  # Preview an older rewrite in the compare frame. The empty row stays the
  # one new lines are saved on. Opening that empty row, or any rewrite when
  # none is empty, is the normal edit screen.
  def reference
    clicked = @journal.rewrites.find(params[:id])
    writing = empty_writing_rewrite

    if writing.nil? || clicked == writing
      @rewrite = clicked
      prepare_rewrite_screen

      respond_to do |format|
        format.turbo_stream { render :create }
        format.html { redirect_to journal_path(@journal), status: :see_other }
      end
    else
      @compared = clicked
      @writing_rewrite = writing
      @reference = clicked

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to journal_path(@journal), status: :see_other }
      end
    end
  end

  # GET /journals/:journal_id/rewrites/parent_reference
  # Put the parent text back in the compare frame.
  def parent_reference
    @compared = @journal
    @writing_rewrite = empty_writing_rewrite || @journal
    @reference = nil

    respond_to do |format|
      format.turbo_stream { render :reference }
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  # GET /journals/:journal_id/rewrite/original
  # A Turbo Stream, so the page-leave hook does not run for this click.
  def original
    @journal.discard_empty_rewrites!
    @journal.rewrites.reset
    @entries = @journal.entries.ordered
    @source_tag = SourceTag::AI_ASSISTANT

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to journal_path(@journal), status: :see_other }
    end
  end

  private

  def prepare_rewrite_screen
    @source_tag = SourceTag::AI_ASSISTANT
  end

  # At most one rewrite on this parent has no lines.
  def empty_writing_rewrite
    @journal.rewrites.where.missing(:entries).order(:id).last
  end
end
