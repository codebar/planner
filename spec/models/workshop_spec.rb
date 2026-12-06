require 'rails_helper'

RSpec.describe Workshop do
  subject(:workshop) { Fabricate(:workshop) }

  include_examples 'Invitable', :workshop_invitation, :workshop
  include_examples DateTimeConcerns, :workshop
  include_examples 'RsvpClosable' do
    before { workshop.rsvp_closes_at = nil }
  end

  context 'with validates' do
    it { is_expected.to validate_presence_of(:chapter_id) }

    describe 'physical workshop host validation' do
      let(:workshop) { Fabricate.build(:workshop_no_sponsor, virtual: false) }

      it 'requires a host for physical workshops' do
        expect(workshop.valid?).to be(false)

        expect(workshop.errors[:host]).to include("can't be blank")
      end

      it 'does not require a host for virtual workshops' do
        workshop = Fabricate.build(:virtual_workshop)

        workshop.valid?
        expect(workshop.errors[:host]).to be_empty
      end

      it 'does not add a host error when a host is submitted' do
        workshop.selected_host_id = '1'

        workshop.valid?
        expect(workshop.errors[:host]).to be_empty
      end

      it 'does not add a host error for an existing host without a new selection' do
        workshop = Fabricate.build(:workshop)

        workshop.valid?
        expect(workshop.errors[:host]).to be_empty
      end

      it 'requires a host when an existing host is explicitly cleared' do
        workshop = Fabricate.build(:workshop)
        workshop.selected_host_id = ''

        expect(workshop.valid?).to be(false)
        expect(workshop.errors[:host]).to include("can't be blank")
      end
    end

    describe '#date_and_time' do
      it 'does not validate if chapter_id blank' do
        workshop.chapter_id = nil
        workshop.date_and_time = nil
        workshop.valid?
        expect(workshop.errors[:date_and_time]).to be_empty
      end

      it 'validate if chapter_id present' do
        workshop.chapter = Fabricate(:chapter)
        workshop.date_and_time = nil
        workshop.valid?
        expect(workshop.errors[:date_and_time]).to include("can't be blank")
      end
    end

    describe '#end_at' do
      it 'does not validate if chapter_id blank' do
        workshop.chapter_id = nil
        workshop.ends_at = nil
        workshop.valid?
        expect(workshop.errors[:ends_at]).to be_empty
      end

      it 'validate if chapter_id present' do
        workshop.chapter = Fabricate(:chapter)
        workshop.ends_at = nil
        workshop.valid?
        expect(workshop.errors[:ends_at]).to include("can't be blank")
      end
    end

    context 'when virtual' do
      before { allow(workshop).to receive(:virtual?).and_return(true) }

      it { is_expected.to validate_presence_of(:slack_channel) }
      it { is_expected.to validate_presence_of(:slack_channel_link) }
      it { is_expected.to validate_numericality_of(:student_spaces).is_greater_than(0) }
      it { is_expected.to validate_numericality_of(:coach_spaces).is_greater_than(0) }
    end

    describe '#rsvp_date_time_fields_must_be_paired' do
      shared_examples_for 'date_time_fields_must_be_paired' do |prefix|
        let(:date_field) { :"#{prefix}_local_date" }
        let(:time_field) { :"#{prefix}_local_time" }

        context 'when both fields are blank' do
          before do
            workshop.public_send(:"#{prefix}_local_date=", nil)
            workshop.public_send(:"#{prefix}_local_time=", nil)
          end

          it 'is valid' do
            workshop.valid?
            expect(workshop.errors[date_field]).to be_empty
            expect(workshop.errors[time_field]).to be_empty
          end
        end

        context 'when both fields are present' do
          before do
            workshop.public_send(:"#{prefix}_local_date=", '12/06/2015')
            workshop.public_send(:"#{prefix}_local_time=", '18:30')
          end

          it 'is valid' do
            workshop.valid?
            expect(workshop.errors[date_field]).to be_empty
            expect(workshop.errors[time_field]).to be_empty
          end
        end

        context 'when only date is missing' do
          before do
            workshop.public_send(:"#{prefix}_local_date=", nil)
            workshop.public_send(:"#{prefix}_local_time=", '18:30')
          end

          it 'is invalid' do
            workshop.valid?
            expect(workshop.errors[date_field]).to include(
              "must be provided together with #{prefix.humanize.downcase} time"
            )
          end
        end

        context 'when only time is missing' do
          before do
            workshop.public_send(:"#{prefix}_local_date=", '12/06/2015')
            workshop.public_send(:"#{prefix}_local_time=", nil)
          end

          it 'is invalid' do
            workshop.valid?
            expect(workshop.errors[time_field]).to include(
              "must be provided together with #{prefix.humanize.downcase} date"
            )
          end
        end
      end

      context 'with rsvp_open' do
        it_behaves_like 'date_time_fields_must_be_paired', 'rsvp_open'
      end

      context 'with rsvp_close' do
        it_behaves_like 'date_time_fields_must_be_paired', 'rsvp_close'
      end
    end

    describe '#rsvp_closes_at' do
      it 'must be before the workshop start time' do
        workshop.date_and_time = Time.zone.now + 1.hour
        workshop.rsvp_closes_at = Time.zone.now + 2.hours

        workshop.valid?
        expect(workshop.errors[:rsvp_close_local_date]).to include('must be before the workshop start time')
      end

      it 'is valid when close time is before workshop start' do
        workshop.date_and_time = Time.zone.now + 2.hours
        workshop.rsvp_closes_at = Time.zone.now + 1.hour

        expect(workshop.valid?).to be(true)
      end

      it 'is valid when no close time is set' do
        workshop.rsvp_closes_at = nil
        expect(workshop.valid?).to be(true)
      end
    end
  end

  context 'with time zone fields' do
    let(:workshop) { Fabricate.build(:workshop, chapter: Fabricate(:chapter, time_zone: 'Pacific Time (US & Canada)')) }
    let(:pacific_time) { ActiveSupport::TimeZone['Pacific Time (US & Canada)'].local(2015, 6, 12, 18, 30) }
    let(:utc_time) { pacific_time.in_time_zone('UTC') }

    context 'with date_and_time' do
      it 'saves the local time in UTC' do
        workshop.update!(
          local_date: '12/06/2015',
          local_time: '18:30'
        )

        expect(workshop.read_attribute(:date_and_time)).to eq(utc_time)
      end

      it 'retrieves the local time from the saved UTC value' do
        workshop.update_attribute(:date_and_time, utc_time)

        expect(workshop.date_and_time).to eq(pacific_time)
        expect(workshop.date_and_time.zone).to eq('PDT')
      end
    end

    context 'when rsvp_opens_at' do
      it 'saves the local time in UTC' do
        workshop.update!(
          rsvp_open_local_date: '12/06/2015',
          rsvp_open_local_time: '18:30'
        )

        expect(workshop.read_attribute(:rsvp_opens_at)).to eq(utc_time)
      end

      it 'retrieves the local time from the saved UTC value' do
        workshop.update_attribute(:rsvp_opens_at, utc_time)

        expect(workshop.rsvp_opens_at).to eq(pacific_time)
        expect(workshop.rsvp_opens_at.zone).to eq('PDT')
      end
    end

    context 'when rsvp_closes_at' do
      it 'saves the local time in UTC' do
        workshop.update!(
          rsvp_close_local_date: '12/06/2015',
          rsvp_close_local_time: '18:30'
        )

        expect(workshop.read_attribute(:rsvp_closes_at)).to eq(utc_time)
      end

      it 'retrieves the local time from the saved UTC value' do
        workshop.update_attribute(:rsvp_closes_at, utc_time)

        expect(workshop.rsvp_closes_at).to eq(pacific_time)
        expect(workshop.rsvp_closes_at.zone).to eq('PDT')
      end
    end
  end

  describe '#effective_rsvp_closes_at' do
    context 'when a close time is set' do
      it 'uses the explicit close time' do
        close_time = 5.hours.from_now
        workshop.rsvp_closes_at = close_time
        workshop.date_and_time = 6.hours.from_now

        expect(workshop.effective_rsvp_closes_at).to eq(close_time)
      end
    end
  end

  describe '#rsvp_available?' do
    context 'when rsvp is available' do
      it 'when the event is in the future' do
        workshop.date_and_time = 1.day.from_now

        expect(workshop.rsvp_available?).to be(true)
      end

      it 'when rsvp_closes_at is in the future' do
        workshop.rsvp_closes_at = 2.hours.from_now

        expect(workshop.rsvp_available?).to be(true)
      end

      it 'when rsvp_closes_at is in another timezone' do
        workshop.rsvp_closes_at = 2.hours.from_now.in_time_zone('Pacific Time (US & Canada)')

        expect(workshop.rsvp_available?).to be(true)
      end
    end

    context 'when rsvp is not available' do
      it 'when rsvp_closes_at is in the past' do
        workshop.rsvp_closes_at = 2.hours.ago

        expect(workshop.rsvp_available?).to be(false)
      end
    end
  end

  describe '#to_s' do
    it 'when physical workshop' do
      expect(workshop.to_s).to eq('Workshop')
    end

    it 'when virtual workshop' do
      workshop = described_class.new(virtual: true)
      expect(workshop.to_s).to eq('Virtual Workshop')
    end
  end

  describe '#scopes' do
    describe '#host' do
      it 'includes workshops with sponsored hosts' do
        workshop_sponsor = Fabricate(:workshop_sponsor, host: true)
        workshop = workshop_sponsor.workshop
        expect(workshop.host).to eq workshop_sponsor.sponsor
      end

      it 'excludes workshops without hosts' do
        workshop_sponsor = Fabricate(:workshop_sponsor, host: false)
        workshop = workshop_sponsor.workshop
        expect(workshop.host).to be_nil
      end

      it 'excludes workshops without sponsor' do
        workshop = Fabricate(:workshop_no_sponsor)
        expect(workshop.host).to be_nil
      end
    end

    context 'with attendances' do
      it '#attendee? for students' do
        attendee_invites = Array.new(1) { Fabricate(:workshop_invitation, workshop:, attending: true) }
        nonattendee_invites = Array.new(2) { Fabricate(:workshop_invitation, workshop:, attending: false) }

        attendee_invites.each { |a| expect(workshop.attendee?(a.member)).to be true }
        nonattendee_invites.each { |a| expect(workshop.attendee?(a.member)).to be false }
      end

      it '#attendee? for coaches' do
        attendee_invites = Array.new(1) { Fabricate(:coach_workshop_invitation, workshop:, attending: true) }
        nonattendee_invites = Array.new(2) { Fabricate(:coach_workshop_invitation, workshop:, attending: false) }

        attendee_invites.each { |a| expect(workshop.attendee?(a.member)).to be true }
        nonattendee_invites.each { |a| expect(workshop.attendee?(a.member)).to be false }
      end
    end

    context 'when waitlist attendance' do
      it '#waitlisted? for students' do
        invitations = Array.new(2) { Fabricate(:workshop_invitation, workshop:) }
        invitations.each { |invitation| WaitingList.add(invitation) }
        attendee_invites = Array.new(1) { Fabricate(:workshop_invitation, workshop:, attending: true) }

        invitations.each { |a| expect(workshop.waitlisted?(a.member)).to be true }
        attendee_invites.each { |a| expect(workshop.waitlisted?(a.member)).to be false }
      end

      it '#waitlisted? for coaches' do
        invitations = Array.new(2) { Fabricate(:coach_workshop_invitation, workshop:) }
        invitations.each { |invitation| WaitingList.add(invitation) }
        attendee_invites = Array.new(1) { Fabricate(:coach_workshop_invitation, workshop:, attending: true) }

        invitations.each { |a| expect(workshop.waitlisted?(a.member)).to be true }
        attendee_invites.each { |a| expect(workshop.waitlisted?(a.member)).to be false }
      end
    end
  end

  describe '#deletable?' do
    # Create the workshop now, so travelling moves the clock away from created_at.
    before { workshop }

    it 'is deletable just after creation when nobody has been invited' do
      expect(workshop.deletable?).to be true
    end

    it 'is deletable until the end of the deletion window' do
      travel(Workshop::DELETION_WINDOW - 1.minute) { expect(workshop.deletable?).to be true }
    end

    it 'is not deletable once the deletion window has passed' do
      travel(Workshop::DELETION_WINDOW + 1.minute) { expect(workshop.deletable?).to be false }
    end

    it 'is not deletable once someone has been invited' do
      Fabricate(:workshop_invitation, workshop:)
      expect(workshop.deletable?).to be false
    end
  end

  describe '#invitable_yet?' do
    it 'is invitable if invitable set to true, no RSVP open time/date set' do
      workshop = Fabricate.build(:workshop, invitable: true)
      expect(workshop.invitable_yet?).to be true
    end

    it 'is invitable if RSVP open date/time in past, and invitable set to false' do
      workshop = Fabricate.build(:workshop, invitable: false, rsvp_opens_at: Time.zone.now - 1.day)
      expect(workshop.invitable_yet?).to be true
    end

    it 'is invitable if RSVP open date/time in future, and invitable set to true' do
      workshop = Fabricate.build(:workshop, invitable: true, rsvp_opens_at: Time.zone.now - 1.day)
      expect(workshop.invitable_yet?).to be true
    end

    it 'is NOT invitable if RSVP open date/time in future, and invitable set to false' do
      workshop = Fabricate.build(:workshop, invitable: false, rsvp_opens_at: Time.zone.now + 1.day)
      expect(workshop.invitable_yet?).to be false
    end
  end

  describe 'check_in_code' do
    it 'generates a check_in_code on create' do
      workshop = Fabricate(:workshop)
      expect(workshop.check_in_code).to be_present
      expect(workshop.check_in_code.split('-').length).to eq(3)
    end

    it 'generates a unique check_in_code' do
      codes = Array.new(3) { Fabricate(:workshop).check_in_code }
      expect(codes.uniq.length).to eq(3)
    end
  end

  describe '#waitlist_closes_at' do
    it 'is the earlier of the custom close time and the freeze' do
      workshop = Fabricate.build(:workshop, date_and_time: 4.hours.from_now, rsvp_closes_at: 3.6.hours.from_now)

      expect(workshop.waitlist_closes_at).to eq(workshop.rsvp_freezes_at)
    end

    it 'is the custom close time when it is before the freeze' do
      workshop = Fabricate.build(:workshop, date_and_time: 4.hours.from_now, rsvp_closes_at: 20.minutes.from_now)

      expect(workshop.waitlist_closes_at).to eq(workshop.rsvp_closes_at)
    end
  end

  describe '#waitlist_open?' do
    it 'is open more than 3.5 hours before the start with no custom close time' do
      workshop = Fabricate.build(:workshop, date_and_time: 2.days.from_now, rsvp_closes_at: nil)

      expect(workshop.waitlist_open?).to be(true)
    end

    it 'is closed at exactly the freeze time' do
      workshop = Fabricate.build(:workshop, date_and_time: 3.5.hours.from_now, rsvp_closes_at: nil)

      expect(workshop.waitlist_open?).to be(false)
    end
  end

  describe '#cancellations_open?' do
    it 'stays open after a custom close time that falls before the freeze' do
      workshop = Fabricate.build(:workshop, date_and_time: 4.hours.from_now, rsvp_closes_at: 3.hours.ago)

      expect(workshop.cancellations_open?).to be(true)
    end

    it 'closes at exactly the freeze time' do
      workshop = Fabricate.build(:workshop, date_and_time: 3.5.hours.from_now, rsvp_closes_at: 1.hour.from_now)

      expect(workshop.cancellations_open?).to be(false)
    end
  end

  describe '#eligible_organisers' do
    let(:chapter_organiser) { Fabricate(:member) }

    before { chapter_organiser.add_role(:organiser, workshop.chapter) }

    it 'includes organisers of the workshop chapter' do
      expect(workshop.eligible_organisers).to include(chapter_organiser)
    end

    it 'excludes organisers of other chapters' do
      other_chapter_organiser = Fabricate(:member)
      other_chapter_organiser.add_role(:organiser, Fabricate(:chapter))

      expect(workshop.eligible_organisers).not_to include(other_chapter_organiser)
    end

    it 'includes a current organiser who does not organise the chapter' do
      current_organiser = Fabricate(:member)
      current_organiser.add_role(:organiser, workshop)

      expect(workshop.eligible_organisers).to include(current_organiser)
    end

    it 'sorts by name' do
      zoe = Fabricate(:member, name: 'Zoe', surname: 'Zebra')
      adam = Fabricate(:member, name: 'Adam', surname: 'Aardvark')
      zoe.add_role(:organiser, workshop.chapter)
      adam.add_role(:organiser, workshop.chapter)

      ids = workshop.eligible_organisers.map(&:id)

      expect(ids.index(adam.id)).to be < ids.index(zoe.id)
    end
  end

  describe '#default_organisers' do
    it 'returns the organisers of the workshop chapter' do
      chapter_organiser = Fabricate(:member)
      chapter_organiser.add_role(:organiser, workshop.chapter)

      expect(workshop.default_organisers).to contain_exactly(chapter_organiser)
    end

    it 'returns no organisers when the workshop has no chapter' do
      expect(Fabricate.build(:workshop, chapter: nil).default_organisers).to be_empty
    end
  end
end
