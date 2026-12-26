# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'Rake tasks skip cancelled workshops' do
  before do
    Rails.application.load_tasks if Rake::Task.tasks.empty?
  end

  it 'reminders:workshop skips cancelled workshops' do
    travel_to(Time.current) do
      active = Fabricate(:workshop, date_and_time: 20.hours.from_now, ends_at: 22.hours.from_now)
      cancelled = Fabricate(:workshop, date_and_time: 20.hours.from_now, ends_at: 22.hours.from_now,
                                       cancelled_at: Time.current)

      manager = instance_double(InvitationManager,
                                send_workshop_attendance_reminders: nil,
                                send_workshop_waiting_list_reminders: nil)
      allow(InvitationManager).to receive(:new).and_return(manager)

      Rake::Task['reminders:workshop'].execute

      expect(manager).to have_received(:send_workshop_attendance_reminders).with(active)
      expect(manager).to have_received(:send_workshop_waiting_list_reminders).with(active)
      expect(manager).not_to have_received(:send_workshop_attendance_reminders).with(cancelled)
      expect(manager).not_to have_received(:send_workshop_waiting_list_reminders).with(cancelled)
    end
  end

  it 'workshop:reminders skips cancelled workshops' do
    active = Fabricate(:workshop, date_and_time: 2.days.from_now, ends_at: 2.days.from_now + 2.hours)
    cancelled = Fabricate(:workshop, date_and_time: 2.days.from_now, ends_at: 2.days.from_now + 2.hours,
                                     cancelled_at: Time.current)
    WaitingList.add(Fabricate(:workshop_invitation, workshop: active, attending: nil), true)
    WaitingList.add(Fabricate(:workshop_invitation, workshop: cancelled, attending: nil), true)

    manager = instance_double(InvitationManager, send_waiting_list_emails: nil)
    allow(InvitationManager).to receive(:new).and_return(manager)

    Rake::Task['workshop:reminders'].execute

    expect(manager).to have_received(:send_waiting_list_emails).with(active)
    expect(manager).not_to have_received(:send_waiting_list_emails).with(cancelled)
  end

  it 'feedback:request skips cancelled workshops' do
    cancelled = Fabricate(:workshop, date_and_time: 6.hours.ago, ends_at: 4.hours.ago, cancelled_at: 1.day.ago)
    Fabricate(:workshop_invitation, workshop: cancelled, role: 'Student', attending: true, automated_rsvp: true)

    expect do
      Rake::Task['feedback:request'].execute
    end.not_to change(FeedbackRequest, :count)
  end
end
