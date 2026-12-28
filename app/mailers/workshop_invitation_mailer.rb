class WorkshopInvitationMailer < ApplicationMailer
  include EmailHeaderHelper
  include ApplicationHelper

  helper ApplicationHelper

  def attending(workshop, member, invitation, waiting_list = false)
    @workshop = WorkshopPresenter.new(workshop)
    @member = member
    @invitation = invitation
    @waiting_list = waiting_list

    subject = t('mailer.workshop_invitation.attending.subject',
                date_time: humanize_date(@workshop.date_and_time, with_time: true))

    attachments['codebar.ics'] = { mime_type: 'text/calendar',
                                   content: WorkshopCalendar.new(workshop, invitation_url(invitation)).ical }

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end

  def attending_reminder(workshop, member, invitation)
    subject = t('mailer.workshop_invitation.attending_reminder.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))
    reminder_setup(workshop, member, invitation, subject)
  end

  def invite_coach(workshop, member, invitation, _log_context = {})
    @workshop = workshop
    @member = member
    @invitation = invitation

    subject = t('mailer.workshop_invitation.invite_coach.subject',
                date_time: humanize_date(@workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, 'no-reply@codebar.io', &:html)
  end

  def invite_student(workshop, member, invitation, _log_context = {})
    @workshop = WorkshopPresenter.new(workshop)
    @member = member
    @invitation = invitation

    subject = t('mailer.workshop_invitation.invite_student.subject',
                date_time: humanize_date(@workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, 'no-reply@codebar.io', &:html)
  end

  def notify_waiting_list(invitation)
    @workshop = WorkshopPresenter.new(invitation.workshop)
    @member = invitation.member
    @invitation = invitation

    subject = t('mailer.workshop_invitation.notify_waiting_list.subject')

    mail_to_member(@member, subject, @workshop.chapter.email, &:html)
  end

  def waiting_list_reminder(workshop, member, invitation)
    subject = t('mailer.workshop_invitation.waiting_list_reminder.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))
    reminder_setup(workshop, member, invitation, subject)
  end

  def cancelled(workshop, member, invitation)
    subject = t('mailer.workshop_invitation.cancelled.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))
    reminder_setup(workshop, member, invitation, subject)
  end

  private

  def reminder_setup(workshop, member, invitation, subject)
    @workshop = WorkshopPresenter.new(workshop)
    @member = member
    @invitation = invitation

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end
end
