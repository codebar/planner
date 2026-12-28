class VirtualWorkshopInvitationMailer < ApplicationMailer
  include EmailHeaderHelper
  include ApplicationHelper

  helper ApplicationHelper

  def attending(workshop, member, invitation, waiting_list = false)
    setup(workshop, invitation, member)
    @waiting_list = waiting_list

    subject = "Attendance Confirmation: #{I18n.t('workshops.virtual.title_with_date',
                                                 chapter: @workshop.chapter.name,
                                                 date: humanize_date(@workshop.date_and_time))}"

    attachments['codebar.ics'] = { mime_type: 'text/calendar',
                                   content: WorkshopCalendar.new(workshop, invitation_url(invitation)).ical }

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end

  def attending_reminder(workshop, member, invitation)
    setup(workshop, invitation, member)
    subject = t('mailer.workshop_invitation.virtual.attending_reminder.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end

  def invite_coach(workshop, member, invitation, _log_context = {})
    setup(workshop, invitation, member)
    subject = t('mailer.workshop_invitation.virtual.invite_coach.subject',
                date_time: humanize_date(@workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, 'no-reply@codebar.io', &:html)
  end

  def invite_student(workshop, member, invitation, _log_context = {})
    setup(workshop, invitation, member)
    subject = t('mailer.workshop_invitation.virtual.invite_student.subject',
                date_time: humanize_date(@workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, 'no-reply@codebar.io', &:html)
  end

  def waiting_list_reminder(workshop, member, invitation)
    setup(workshop, invitation, member)
    subject = t('mailer.workshop_invitation.waiting_list_reminder.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end

  def cancelled(workshop, member, invitation)
    setup(workshop, invitation, member)
    subject = t('mailer.workshop_invitation.virtual.cancelled.subject',
                date_time: humanize_date(workshop.date_and_time, with_time: true))

    mail_to_member(member, subject, @workshop.chapter.email, &:html)
  end

  private

  def setup(workshop, invitation, member)
    @workshop = WorkshopPresenter.new(workshop)
    @member = member
    @invitation = invitation
  end
end
