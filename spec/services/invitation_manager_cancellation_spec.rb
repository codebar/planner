# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InvitationManager do
  let(:manager) { described_class.new }
  let(:initiator) { Fabricate(:member) }
  let(:workshop) do
    Fabricate(:workshop,
              date_and_time: 2.days.from_now,
              ends_at: 2.days.from_now + 2.hours,
              cancelled_at: Time.current,
              cancellation_reason: 'Host unavailable')
  end
  let(:member) { Fabricate(:member) }
  let(:waitlisted_member) { Fabricate(:member) }

  before do
    Fabricate(:workshop_invitation, workshop:, member:, attending: true, automated_rsvp: true)
    waitlisted_invitation = Fabricate(:workshop_invitation, workshop:, member: waitlisted_member,
                                                            role: 'Student', attending: nil)
    WaitingList.add(waitlisted_invitation, true)
  end

  it 'emails both confirmed attendees and waitlisted members and records an InvitationLog' do
    expect do
      manager.send_workshop_cancellation_emails_without_delay(workshop, initiator.id)
    end.to change(InvitationLog.where(action: :cancellation, loggable: workshop), :count).by(1)

    log = InvitationLog.where(action: :cancellation, loggable: workshop).last
    expect(log).to have_attributes(status: 'completed', success_count: 2, total_invitees: 2)
  end

  it 'skips reminders, waitlist alerts, and invitations for cancelled workshops' do
    allow(WorkshopInvitationMailer).to receive(:attending_reminder)
    allow(WorkshopInvitationMailer).to receive(:waiting_list_reminder)
    allow(WorkshopInvitationMailer).to receive(:notify_waiting_list)
    allow(WorkshopInvitationMailer).to receive(:invite_student)

    manager.send_workshop_attendance_reminders_without_delay(workshop)
    manager.send_workshop_waiting_list_reminders_without_delay(workshop)
    manager.send_waiting_list_emails_without_delay(workshop)
    manager.send_workshop_emails_without_delay(workshop, 'everyone', initiator.id)

    expect(WorkshopInvitationMailer).not_to have_received(:attending_reminder)
    expect(WorkshopInvitationMailer).not_to have_received(:waiting_list_reminder)
    expect(WorkshopInvitationMailer).not_to have_received(:notify_waiting_list)
    expect(WorkshopInvitationMailer).not_to have_received(:invite_student)
  end
end
