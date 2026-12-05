# frozen_string_literal: true

# An empty rewrite exists only while its screen is open. Back to journal
# removes it. So does every other way off that screen: refresh, the home
# page, Today's or All, or another journal. The R chip is gone when the
# journal is opened again, and empty chips cannot pile up.
#
# Requests that are still on that rewrite (the entry form, the assistant,
# an R chip) keep the row. Turbo's hover prefetch is not a visit, so it
# does not delete either; the journal pages turn prefetch off so the real
# click is the request that deletes.
module DiscardsEmptyRewrites
  extend ActiveSupport::Concern

  included do
    before_action :discard_abandoned_empty_rewrites
  end

  private

  def discard_abandoned_empty_rewrites
    return unless Current.user
    return unless leaving_the_open_rewrite?
    return if request_targets_a_rewrite?

    Journal.discard_empty_rewrites_for(Current.user)
  end

  def leaving_the_open_rewrite?
    return false if prefetch_request?

    full_page_visit? || journal_list_stream?
  end

  # A document navigation. Turbo Stream's MIME type contains "html", so
  # format.html? is true for those responses and cannot be used here.
  # A frame request (closing notes, Compare) stays on the open page.
  def full_page_visit?
    request.format.symbol == :html && !turbo_frame_request?
  end

  def turbo_frame_request?
    frame = request.headers["Turbo-Frame"].to_s
    frame.present? && frame != "_top"
  end

  # Today's and All replace the open journal without loading a new document.
  def journal_list_stream?
    request.format.turbo_stream? &&
      controller_path == "journals" &&
      action_name.in?(%w[index all])
  end

  def prefetch_request?
    purpose = [
      request.headers["X-Sec-Purpose"],
      request.headers["Sec-Purpose"],
      request.headers["Purpose"]
    ].compact.join(" ")

    purpose.include?("prefetch")
  end

  # The rewrite screen's own requests name that rewrite. drafts#show names
  # the draft, so an HTML hit can redirect without deleting that row first.
  def request_targets_a_rewrite?
    id = if controller_path.in?(%w[rewrites drafts]) && action_name == "show"
      params[:id]
    elsif params[:journal_id].present?
      params[:journal_id]
    elsif controller_path == "journals"
      params[:id]
    end
    return false if id.blank?

    Current.user.journals.where.not(source_journal_id: nil).exists?(id)
  end
end
