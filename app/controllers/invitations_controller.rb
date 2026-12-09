class InvitationsController < ApplicationController
  include RoleChoiceConcerns
  # The invitation token in the URL is the authenticator for these actions;
  # CSRF is redundant and fails when browsers withhold the session cookie
  # (e.g. Safari/WebKit ITP on cross-site navigation). Same rationale as
  # FeedbackController#submit (PR #2641, Rollbar #535).
  skip_forgery_protection only: %i[attend reject]

  before_action :require_login, only: [:index]
  before_action :set_invitation, only: %i[show attend reject]

  def index
    @upcoming_workshop = Workshop.not_cancelled.upcoming.first

    upcoming_invitations = WorkshopInvitation.where(member: current_user)
                                             .joins(:workshop)
                                             .merge(Workshop.not_cancelled.upcoming)
                                             .includes(workshop: :chapter)
    @upcoming_invitations = InvitationPresenter.decorate_collection(upcoming_invitations)

    @attended_invitations = WorkshopInvitation.where(member: current_user)
                                              .attended
                                              .includes(workshop: :chapter)
  end

  def show
    @event = EventPresenter.new(@invitation.event)
    @host_address = AddressPresenter.new(@event.venue.address) if @event.venue.present?
    @member = @invitation.member
    @role_choice = role_choice_available?(@invitation) && !@member.already_attending(@event)
  end

  def attend
    event = @invitation.event
    return redirect_back fallback_location: root_path, notice: t('messages.already_rsvped') if @invitation.attending?
    unless event.rsvp_available?
      return redirect_back fallback_location: root_path,
                           notice: t('messages.invitations.rsvps_closed')
    end

    role = chosen_role(@invitation)

    if (role == 'Student' && event.student_spaces?) || (role == 'Coach' && event.coach_spaces?)
      @invitation.update!(attending: true, role:)

      MemberActivityRecorder.record(actor: @invitation.member, key: 'event_invitation.rsvp',
                                    trackable: @invitation)

      notice = t('messages.invitations.spot_confirmed', event: @invitation.event.name)

      unless event.confirmation_required || event.surveys_required
        @invitation.update!(verified: true)
        EventInvitationMailer.attending(@invitation.event, @invitation.member, @invitation).deliver_now
      end
      notice = t('messages.invitations.spot_not_confirmed') if event.surveys_required
      redirect_back fallback_location: root_path, notice:
    else
      email = event.chapters.present? ? event.chapters.first.email : 'hello@codebar.io'
      redirect_back(
        fallback_location: root_path,
        notice: t('messages.invitations.event.no_available_seats', email:)
      )
    end
  end

  def reject
    unless @invitation.attending?
      return redirect_back(
        fallback_location: root_path,
        notice: t('messages.not_attending_already')
      )
    end

    @invitation.update!(attending: false)
    MemberActivityRecorder.record(actor: @invitation.member, key: 'event_invitation.rejected',
                                  trackable: @invitation)
    redirect_back(
      fallback_location: root_path,
      notice: t('messages.rejected_invitation', name: @invitation.member.name)
    )
  end

  def rsvp_meeting
    return redirect_back fallback_location: root_path, notice: 'Please login first' unless logged_in?

    invitation = load_invitation
    meeting = invitation.meeting
    unless meeting.rsvp_available?
      return redirect_back fallback_location: root_path,
                           notice: t('messages.invitations.rsvps_closed')
    end

    if invitation.update(attending: true)
      MemberActivityRecorder.record(actor: current_user, key: 'meeting_invitation.rsvp',
                                    trackable: invitation)
      MeetingInvitationMailer.attending(meeting, current_user).deliver_now
      redirect_to meeting_path(meeting, token: invitation.token),
                  notice: t('messages.invitations.meeting.rsvp')
    else
      redirect_back fallback_location: root_path, notice: 'Sorry, something went wrong'
    end
  end

  def cancel_meeting
    @invitation = MeetingInvitation.find_by!(token: params[:token])

    @invitation.update!(attending: false)

    MemberActivityRecorder.record(actor: @invitation.member, key: 'meeting_invitation.cancelled',
                                  trackable: @invitation)

    redirect_back fallback_location: root_path, notice: t('messages.invitations.meeting.cancel')
  end

  private

  def set_invitation
    @invitation = Invitation.find_by!(token: params[:token])
  end

  def load_invitation
    if params[:token].present?
      MeetingInvitation.find_by(token: params[:token], member: current_user)
    else
      meeting = Meeting.find_by(slug: params[:meeting_id])
      MeetingInvitation.new(meeting:, member: current_user, role: 'Participant')
    end
  end
end
