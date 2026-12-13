# frozen_string_literal: true

class CheckInsController < ApplicationController
  include RoleChoiceConcerns
  before_action :load_check_in_target
  before_action :store_referer_path, only: [:new]
  before_action :authenticate_member!, only: %i[new create confirm]

  def new
    @invitation = find_invitation
    @suggested_role = infer_role
    @already_checked_in = already_checked_in?(@invitation)
  end

  def create
    role = permitted_role
    existing = find_invitation

    if existing
      return redirect_to check_in_confirm_path if already_checked_in?(existing)

      if existing.role != role
        unless role_changeable?(existing)
          return redirect_to check_in_new_path, alert: mismatch_role_message(existing.role)
        end
        unless role_permitted?(current_user, role)
          return redirect_to check_in_new_path, alert: not_subscribed_role_message(role)
        end
      end
    elsif !role_permitted?(current_user, role)
      return redirect_to check_in_new_path, alert: not_subscribed_role_message(role)
    end

    unless @check_in_target.check_in_open?
      return redirect_to check_in_new_path, alert: 'Check-in is not currently open.'
    end

    if @check_in_target.respond_to?(:waitlisted?) && @check_in_target.waitlisted?(current_user)
      return redirect_to check_in_new_path, alert: 'You are on the waiting list and cannot check in.'
    end

    invitation = existing || find_or_create_invitation(role)

    unless @check_in_target.spaces_available_for?(role) || invitation.attending?
      return redirect_to check_in_new_path, alert: "There are no #{role} spaces left."
    end

    mark_attended(invitation, role)
    redirect_to check_in_confirm_path
  rescue ActionController::ParameterMissing
    redirect_to check_in_new_path, alert: 'Please select a valid role (Student or Coach).'
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    redirect_to check_in_new_path, alert: e.message
  end

  def confirm
    @invitation = find_invitation
  end

  private

  def load_check_in_target
    @check_in_target = Event.find_by(check_in_code: params[:code]) ||
                       Workshop.find_by(check_in_code: params[:code])
    raise ActiveRecord::RecordNotFound unless @check_in_target
  end

  helper_method :check_in_new_path, :check_in_confirm_path

  def check_in_new_path
    code = @check_in_target.check_in_code
    if @check_in_target.is_a?(Event)
      check_in_e_path(code:)
    else
      check_in_w_path(code:)
    end
  end

  def check_in_confirm_path
    code = @check_in_target.check_in_code
    if @check_in_target.is_a?(Event)
      check_in_e_confirm_path(code:)
    else
      check_in_w_confirm_path(code:)
    end
  end

  def store_referer_path
    session[:referer_path] = request.path unless logged_in?
  end

  def already_checked_in?(invitation)
    return false unless invitation

    if @check_in_target.is_a?(Event)
      invitation.verified?
    else
      invitation.attended?
    end
  end

  def mismatch_role_message(role)
    "You are already registered as a #{role}. Please select that role."
  end

  def find_invitation
    if @check_in_target.is_a?(Event)
      Invitation.find_by(event: @check_in_target, member: current_user)
    else
      WorkshopInvitation.find_by(workshop: @check_in_target, member: current_user)
    end
  end

  def find_or_create_invitation(role)
    if @check_in_target.is_a?(Event)
      Invitation.create_or_find_by(event: @check_in_target, member: current_user, role:)
    else
      WorkshopInvitation.create_or_find_by(workshop: @check_in_target, member: current_user, role:)
    end
  end

  def mark_attended(invitation, role)
    invitation.update!(check_in_attributes(invitation).merge(role:))
    MemberActivityRecorder.record(actor: invitation.member, key: 'member.checked_in',
                                  trackable: invitation)
    WorkingGroups::Service.for(@check_in_target).safe_on_check_in(invitation) if @check_in_target.is_a?(Workshop)
  end

  def check_in_attributes(invitation)
    attrs = { attending: true, source: InvitationConcerns::SOURCE_CHECK_IN }
    return attrs.merge(verified: true) if @check_in_target.is_a?(Event)

    attrs.merge(attended: true, checked_in_at: invitation.checked_in_at || Time.zone.now, automated_rsvp: true)
  end

  def permitted_role
    role = params.expect(:role)
    return role if %w[Student Coach].include?(role)

    raise ActionController::ParameterMissing, :role
  end

  def infer_role
    return @invitation.role if @invitation.present?

    groups = current_user.groups
    student = groups.students.any?
    coach = groups.coaches.any?

    if student && !coach
      'Student'
    elsif coach && !student
      'Coach'
    end
  end
end
