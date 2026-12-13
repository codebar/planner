require 'rails_helper'

RSpec.describe Event do
  subject(:event) { Fabricate(:event) }

  include_examples 'Invitable', :invitation, :event
  include_examples DateTimeConcerns, :event
  include_examples 'RsvpClosable'

  context 'with validates' do
    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_presence_of(:info) }
    it { is_expected.to validate_presence_of(:schedule) }
    it { is_expected.to validate_presence_of(:description) }
    it { is_expected.to validate_presence_of(:date_and_time) }
    it { is_expected.to validate_presence_of(:ends_at) }
    it { is_expected.to validate_uniqueness_of(:slug) }
    it { is_expected.to validate_numericality_of(:coach_spaces) }
    it { is_expected.to validate_numericality_of(:student_spaces) }

    describe '#invitablility' do
      it 'does not validate if invitable false' do
        event.invitable = false
        event.coach_spaces = nil
        event.student_spaces = nil

        event.valid?

        expect(event.errors[:coach_spaces]).not_to include('must be set')
        expect(event.errors[:student_spaces]).not_to include('must be set')
      end

      context 'with invitable true' do
        it 'validates coach_spaces' do
          event.invitable = true
          event.coach_spaces = nil

          event.valid?

          expect(event.errors[:coach_spaces]).to include('must be set')
        end

        it 'validates student_spaces' do
          event.invitable = true
          event.student_spaces = nil

          event.valid?

          expect(event.errors[:student_spaces]).to include('must be set')
        end

        it 'does not validates invitable if student spaces and coach spaces present' do
          event.invitable = true
          event.coach_spaces = 1
          event.student_spaces = 1

          event.valid?

          expect(event.errors[:invitable])
            .not_to include('Fill in all invitations details to make the event invitable')
        end

        it 'validates invitable if student spaces or coach spaces missing' do
          event.invitable = true
          event.coach_spaces = 1
          event.student_spaces = nil

          event.valid?

          expect(event.errors[:invitable])
            .to include('Fill in all invitations details to make the event invitable')
        end

        it 'validates invitable if both student spaces and coach spaces missing' do
          event.invitable = true
          event.coach_spaces = nil
          event.student_spaces = nil

          event.valid?

          expect(event.errors[:invitable])
            .to include('Fill in all invitations details to make the event invitable')
        end
      end
    end
  end

  describe 'check_in_code' do
    it 'generates a check_in_code on create' do
      event = Fabricate(:event)
      expect(event.check_in_code).to be_present
      expect(event.check_in_code.split('-').length).to eq(3)
    end

    it 'generates a unique check_in_code' do
      codes = Array.new(3) { Fabricate(:event).check_in_code }
      expect(codes.uniq.length).to eq(3)
    end
  end

  describe '#verified_students' do
    it 'returns all students who have verified their attendance' do
      event = Fabricate(:event)
      Array.new(1) { Fabricate(:invitation, event:, attending: true) }
      Array.new(2) { Fabricate(:invitation, event:, attending: true, verified: true) }

      expect(event.verified_students.count).to eq(2)
    end
  end

  describe '.single_chapter' do
    it 'includes only events linked to exactly one chapter' do
      single = Fabricate(:event)
      single.chapters = [Fabricate(:chapter)]
      multi = Fabricate(:event)
      multi.chapters = [Fabricate(:chapter), Fabricate(:chapter)]

      expect(described_class.single_chapter).to include(single)
      expect(described_class.single_chapter).not_to include(multi)
    end
  end

  describe '#eligible_organisers' do
    it 'includes admins and organisers' do
      admin = Fabricate(:member)
      admin.add_role(:admin)
      organiser = Fabricate(:member)
      organiser.add_role(:organiser, Fabricate(:chapter))

      expect(event.eligible_organisers).to include(admin, organiser)
    end

    it 'excludes members who are neither' do
      expect(event.eligible_organisers).not_to include(Fabricate(:member))
    end
  end
end
