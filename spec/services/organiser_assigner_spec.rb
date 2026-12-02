require 'rails_helper'

RSpec.describe OrganiserAssigner do
  let(:workshop) { Fabricate(:workshop) }
  let(:chapter) { workshop.chapter }
  let(:eligible_organiser) { Fabricate(:member) }

  before { eligible_organiser.add_role(:organiser, chapter) }

  describe '.validation_error' do
    it 'accepts absent ids' do
      expect(described_class.validation_error(workshop, nil)).to be_nil
    end

    it 'accepts the blank sentinel' do
      expect(described_class.validation_error(workshop, [''])).to be_nil
    end

    it 'accepts an empty array' do
      expect(described_class.validation_error(workshop, [])).to be_nil
    end

    it 'accepts an eligible organiser' do
      expect(described_class.validation_error(workshop, [eligible_organiser.id.to_s])).to be_nil
    end

    it 'rejects a non-array value' do
      expect(described_class.validation_error(workshop, 'not-an-array')).to eq('organiser_ids must be an array of ids')
    end

    it 'rejects an id that matches no member' do
      expect(described_class.validation_error(workshop, ['999999999']))
        .to eq('Unknown organiser IDs: 999999999')
    end

    it 'rejects a member outside the eligible set' do
      outsider = Fabricate(:member)

      expect(described_class.validation_error(workshop, [outsider.id.to_s])).to eq('Select valid organisers.')
    end

    it 'rejects a non-numeric id' do
      expect(described_class.validation_error(workshop, ['abc'])).to eq('Select valid organisers.')
    end

    it 'rejects the zero id' do
      expect(described_class.validation_error(workshop, ['0'])).to eq('Select valid organisers.')
    end

    it 'rejects an id that only coerces to an eligible id' do
      expect(described_class.validation_error(workshop, ["#{eligible_organiser.id}abc"]))
        .to eq('Select valid organisers.')
    end

    it 'rejects a nested hash instead of raising' do
      expect(described_class.validation_error(workshop, [{ 'id' => eligible_organiser.id.to_s }]))
        .to eq('Select valid organisers.')
    end
  end

  describe '#call' do
    context 'when ids are absent' do
      it 'leaves the roster unchanged' do
        organiser = Fabricate(:member)
        organiser.add_role(:organiser, workshop)

        described_class.new(workshop, nil).call

        expect(workshop.reload.organisers).to contain_exactly(organiser)
      end

      it 'grants the defaults when defaults are given' do
        existing_organiser = Fabricate(:member)
        existing_organiser.add_role(:organiser, workshop)

        described_class.new(workshop, nil, default_ids: [eligible_organiser.id.to_s]).call

        expect(workshop.reload.organisers).to contain_exactly(existing_organiser, eligible_organiser)
      end
    end

    context 'when the submission is blank' do
      it 'revokes every organiser' do
        organiser = Fabricate(:member)
        organiser.add_role(:organiser, workshop)

        described_class.new(workshop, ['']).call

        expect(workshop.reload.organisers).to be_empty
      end

      it 'grants the defaults instead of clearing the roster' do
        described_class.new(workshop, [''], default_ids: [eligible_organiser.id.to_s]).call

        expect(workshop.reload.organisers).to contain_exactly(eligible_organiser)
      end
    end

    context 'when ids are given' do
      it 'grants the submitted organisers and revokes the rest' do
        removed = Fabricate(:member)
        removed.add_role(:organiser, workshop)

        described_class.new(workshop, [eligible_organiser.id.to_s]).call

        expect(workshop.reload.organisers).to contain_exactly(eligible_organiser)
        expect(removed.has_role?(:organiser, workshop)).to be(false)
      end

      it 'ignores blank values mixed into the list' do
        described_class.new(workshop, ['', eligible_organiser.id.to_s]).call

        expect(workshop.reload.organisers).to contain_exactly(eligible_organiser)
      end
    end

    context 'when the submission is rejected' do
      it 'changes nothing for an unknown id' do
        existing = Fabricate(:member)
        existing.add_role(:organiser, workshop)

        expect do
          described_class.new(workshop, [eligible_organiser.id.to_s, '999999999']).call
        end.to raise_error(ArgumentError, 'Unknown organiser IDs: 999999999')

        expect(workshop.reload.organisers).to contain_exactly(existing)
      end

      it 'changes nothing for an ineligible member' do
        existing = Fabricate(:member)
        existing.add_role(:organiser, workshop)
        outsider = Fabricate(:member)

        expect do
          described_class.new(workshop, [outsider.id.to_s]).call
        end.to raise_error(ArgumentError, 'Select valid organisers.')

        expect(workshop.reload.organisers).to contain_exactly(existing)
      end

      it 'changes nothing for a non-array value' do
        existing = Fabricate(:member)
        existing.add_role(:organiser, workshop)

        expect do
          described_class.new(workshop, 'not-an-array').call
        end.to raise_error(ArgumentError, 'organiser_ids must be an array of ids')

        expect(workshop.reload.organisers).to contain_exactly(existing)
      end

      it 'changes nothing for a coerced id' do
        existing = Fabricate(:member)
        existing.add_role(:organiser, workshop)

        expect do
          described_class.new(workshop, ["#{eligible_organiser.id}abc"]).call
        end.to raise_error(ArgumentError, 'Select valid organisers.')

        expect(workshop.reload.organisers).to contain_exactly(existing)
      end
    end

    it 'rolls back grants when a later roster change fails' do
      existing_organiser = Fabricate(:member)
      existing_organiser.add_role(:organiser, workshop)
      allow(Member).to receive(:find).and_call_original
      allow(Member).to receive(:find).with(existing_organiser.id).and_return(existing_organiser)
      allow(existing_organiser).to receive(:revoke).and_raise(StandardError, 'revoke failed')

      expect do
        described_class.new(workshop, [eligible_organiser.id.to_s]).call
      end.to raise_error(StandardError, 'revoke failed')

      expect(workshop.reload.organisers).to contain_exactly(existing_organiser)
    end
  end
end
