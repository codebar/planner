# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WorkshopInvitationMailer do
  let(:workshop) do
    Fabricate(:workshop,
              date_and_time: 2.days.from_now,
              ends_at: 2.days.from_now + 2.hours,
              cancelled_at: Time.current,
              cancellation_reason: 'Host unavailable')
  end
  let(:virtual_workshop) do
    Fabricate(:virtual_workshop,
              date_and_time: 2.days.from_now,
              ends_at: 2.days.from_now + 2.hours,
              cancelled_at: Time.current,
              cancellation_reason: 'Organiser illness')
  end
  let(:member) { Fabricate(:member) }
  let(:invitation) { Fabricate(:workshop_invitation, workshop:, member:, attending: true, automated_rsvp: true) }

  it 'renders the in-person cancellation email with the organiser note' do
    mail = described_class.cancelled(workshop, member, invitation)

    expect(mail.to).to eq([member.email])
    expect(mail.from).to eq([workshop.chapter.email])
    expect(mail.subject).to include('Workshop Cancelled:')
    expect(mail.body.encoded).to include('Host unavailable')
    expect(mail.body.encoded).to include(workshop.chapter.email)
  end

  it 'renders the virtual workshop cancellation email with the organiser note' do
    v_inv = Fabricate(:workshop_invitation, workshop: virtual_workshop, member:, attending: true, automated_rsvp: true)
    mail = VirtualWorkshopInvitationMailer.cancelled(virtual_workshop, member, v_inv)

    expect(mail.to).to eq([member.email])
    expect(mail.from).to eq([virtual_workshop.chapter.email])
    expect(mail.subject).to include('Virtual Workshop Cancelled:')
    expect(mail.body.encoded).to include('Organiser illness')
  end
end
