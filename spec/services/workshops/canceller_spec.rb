# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Workshops::Canceller do
  let(:workshop) { Fabricate(:workshop, date_and_time: 2.days.from_now, ends_at: 2.days.from_now + 2.hours) }
  let(:actor) { Fabricate(:member) }
  let(:notifier) { instance_double(InvitationManager, send_workshop_cancellation_emails: nil) }

  let!(:attending_student) do
    Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: true, automated_rsvp: true)
  end
  let!(:attending_coach) do
    Fabricate(:workshop_invitation, workshop:, role: 'Coach', attending: true, automated_rsvp: true)
  end
  let!(:waitlisted_student) do
    inv = Fabricate(:workshop_invitation, workshop:, role: 'Student', attending: nil)
    WaitingList.add(inv, true)
    inv
  end
  let!(:banned_attendee) do
    member = Fabricate(:member)
    Fabricate(:ban, member:, permanent: true)
    Fabricate(:workshop_invitation, workshop:, member:, role: 'Student', attending: true, automated_rsvp: true)
  end

  describe 'Workshops::CancellationSummary' do
    it 'summarises non-banned attending and waitlisted members by role' do
      summary = Workshops::CancellationSummary.for(workshop)

      expect(summary.attending_students_count).to eq(1)
      expect(summary.attending_coaches_count).to eq(1)
      expect(summary.waitlisted_students_count).to eq(1)
      expect(summary.waitlisted_coaches_count).to eq(0)
      expect(summary.total_recipients_count).to eq(3)
      expect(summary.confirmation_phrase).to eq("CANCEL #{workshop.id}")
    end

    it 'returns deduplicated non-banned recipients including waitlist' do
      recipients = Workshops::CancellationSummary.recipients_for(workshop)

      expect(recipients.map(&:id)).to contain_exactly(attending_student.id, attending_coach.id, waitlisted_student.id)
      expect(recipients.map(&:id)).not_to include(banned_attendee.id)
    end
  end

  describe '.call' do
    it 'cancels the workshop, persists metadata, records activity, and notifies recipients' do
      outcome = described_class.call(
        workshop:,
        actor:,
        confirmation: "CANCEL #{workshop.id}",
        reason: '  Host office closed due to storm  ',
        notifier:
      )

      expect(outcome).to be_cancelled
      expect(outcome.notified_count).to eq(3)
      expect(workshop.reload).to have_attributes(
        cancelled?: true,
        cancelled_by: actor,
        cancellation_reason: 'Host office closed due to storm'
      )
      expect(notifier).to have_received(:send_workshop_cancellation_emails).with(workshop, actor.id)
      expect(PublicActivity::Activity.where(key: 'workshop.cancelled', trackable: workshop, owner: actor)).to exist
    end

    it 'closes RSVP, waiting list, member cancellations, and self check-in' do
      described_class.call(workshop:, actor:, confirmation: "CANCEL #{workshop.id}", notifier:)
      workshop.reload

      expect(workshop).to have_attributes(
        rsvp_available?: false,
        waitlist_open?: false,
        cancellations_open?: false,
        check_in_open?: false
      )
    end

    it 'rejects a mismatched confirmation phrase without mutating the workshop' do
      outcome = described_class.call(
        workshop:,
        actor:,
        confirmation: 'CANCEL 999999',
        notifier:
      )

      expect(outcome).to be_invalid_confirmation
      expect(workshop.reload).not_to be_cancelled
      expect(notifier).not_to have_received(:send_workshop_cancellation_emails)
    end

    it 'rejects a reason longer than MAX_REASON_LENGTH' do
      outcome = described_class.call(
        workshop:,
        actor:,
        confirmation: "CANCEL #{workshop.id}",
        reason: 'a' * (described_class::MAX_REASON_LENGTH + 1),
        notifier:
      )

      expect(outcome).to be_reason_too_long
      expect(workshop.reload).not_to be_cancelled
      expect(notifier).not_to have_received(:send_workshop_cancellation_emails)
    end

    it 'is idempotent and does not re-notify when called twice' do
      first = described_class.call(workshop:, actor:, confirmation: "CANCEL #{workshop.id}", notifier:)
      second = described_class.call(workshop:, actor:, confirmation: "CANCEL #{workshop.id}", notifier:)

      expect(first).to be_cancelled
      expect(second).to be_already_cancelled
      expect(notifier).to have_received(:send_workshop_cancellation_emails).once
    end

    it 'refuses to cancel a past workshop' do
      past = Fabricate(:past_workshop)

      outcome = described_class.call(workshop: past, actor:, confirmation: "CANCEL #{past.id}", notifier:)

      expect(outcome).to be_not_cancellable
      expect(past.reload).not_to be_cancelled
      expect(notifier).not_to have_received(:send_workshop_cancellation_emails)
    end
  end
end
