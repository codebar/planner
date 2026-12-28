class WaitingListsController < ApplicationController
  include WorkshopInvitationConcerns
  include RoleChoiceConcerns

  # The invitation token in the URL is the authenticator for these actions;
  # CSRF is redundant and fails when browsers withhold the session cookie
  # (e.g. Safari/WebKit ITP on cross-site navigation). Same rationale as
  # FeedbackController#submit (PR #2641, Rollbar #535).
  skip_forgery_protection only: %i[create destroy]

  def create
    # Joins and leaves stop at the earlier of the RSVP close time and the
    # 3.5-hour freeze, so the waitlist handed to security stays stable.
    return back_with_message(waitlist_closed_message) if waitlist_closed?

    @invitation.assign_attributes(invitation_params.merge(role: chosen_role(@invitation)))

    return back_with_message(@invitation.errors.full_messages) unless @invitation.valid?(:waitinglist)

    join_waiting_list

    back_with_message(waiting_list_message)
  end

  def destroy
    return back_with_message(waitlist_closed_message) if waitlist_closed?

    entry = WaitingList.find_by(invitation_id: @invitation.id)
    unless entry
      return redirect_to(invitation_path(@invitation),
                         notice: 'You are not on the waiting list')
    end

    entry.destroy
    MemberActivityRecorder.record(actor: @invitation.member, key: 'waiting_list.left',
                                  trackable: @invitation)

    redirect_to invitation_path(@invitation), notice: 'You have been removed from the waiting list'
  end

  private

  def join_waiting_list
    @invitation.save!
    WaitingList.add(@invitation, auto_rsvp)
    MemberActivityRecorder.record(
      actor: @invitation.member,
      key: 'waiting_list.joined',
      trackable: @invitation
    )
  end

  def waiting_list_message
    if auto_rsvp
      'You have been added to the waiting list'
    else
      'We will send you an email if any spots become available'
    end
  end

  def waitlist_closed?
    !@invitation.workshop.waitlist_open?
  end

  def waitlist_closed_message
    return t('workshops.cancelled.rsvp_closed') if @invitation.workshop.cancelled?

    t('messages.waiting_list.closed')
  end

  def token
    params.permit(:invitation_id)[:invitation_id]
  end

  def auto_rsvp
    true
  end
end
