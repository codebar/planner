require 'rails_helper'

RSpec.describe Sponsor, '#avatar' do
  def logo
    Rack::Test::UploadedFile.new(Rails.root.join('app/assets/images/sponsors/bloomberg.png'), 'image/png')
  end

  let(:sponsor) { Fabricate(:sponsor, avatar: logo) }
  let(:key) { 'previous.png' }

  it 'assigns an identity on upload and replaces it on a same-name upload in the avatar save' do
    previous = sponsor.reload.avatar_upload_id
    expect(previous).to be_present
    sponsor.update_columns(workshop_preview_key: key)
    sponsor.update!(avatar: logo)

    expect(sponsor.saved_changes.keys).to include('avatar', 'avatar_upload_id', 'workshop_preview_key')
    expect(sponsor.reload.avatar_upload_id).to be_present
    expect(sponsor.avatar_upload_id).not_to eq(previous)
    expect(sponsor.workshop_preview_key).to be_nil
  end

  it 'clears even a preview published after the sponsor was loaded' do
    described_class.where(id: sponsor.id).update_all(workshop_preview_key: key)
    sponsor.update!(avatar: logo)
    expect(sponsor.reload.workshop_preview_key).to be_nil
  end

  it 'preserves the upload and key on unrelated edits' do
    sponsor.update_columns(workshop_preview_key: key)
    previous = sponsor.avatar_upload_id
    sponsor.update!(name: 'Renamed')
    expect(sponsor.reload.avatar_upload_id).to eq(previous)
    expect(sponsor.workshop_preview_key).to eq(key)
  end

  it 'clears both fields when the avatar is removed' do
    sponsor.update_columns(workshop_preview_key: key)
    sponsor.remove_avatar = true
    sponsor.save!(validate: false)
    expect(sponsor.reload[:avatar]).to be_blank
    expect(sponsor.avatar_upload_id).to be_nil
    expect(sponsor.workshop_preview_key).to be_nil
  end

  it 'clears an upload ID assigned by backfill after the removal form was loaded' do
    sponsor.update_columns(avatar_upload_id: nil)
    described_class.where(id: sponsor.id).update_all(avatar_upload_id: SecureRandom.uuid, workshop_preview_key: key)
    sponsor.remove_avatar = true
    sponsor.save!(validate: false)
    expect(sponsor.reload.avatar_upload_id).to be_nil
    expect(sponsor.workshop_preview_key).to be_nil
  end

  shared_examples 'preserves the stored upload' do |failure|
    it 'retains the original file, identity and published preview' do
      sponsor.update_columns(workshop_preview_key: key)
      previous = sponsor.avatar_upload_id
      path = sponsor.avatar.path
      bytes = File.binread(path)
      if failure
        expect { attempt.call }.to raise_error(failure)
      else
        attempt.call
      end
      expect(sponsor.reload.avatar.path).to eq(path)
      expect(File.binread(path)).to eq(bytes)
      expect(sponsor.avatar_upload_id).to eq(previous)
      expect(sponsor.workshop_preview_key).to eq(key)
    end
  end

  context 'when the transaction rolls back' do
    let(:attempt) do
      lambda do
        described_class.transaction(requires_new: true) do
          replacement = logo
          replacement.tempfile.truncate(0)
          replacement.tempfile.rewind
          replacement.tempfile.write(File.binread(Rails.root.join('app/assets/images/sponsors/8th-Light.png')))
          replacement.tempfile.rewind
          sponsor.update!(avatar: replacement)
          raise ActiveRecord::Rollback
        end
      end
    end

    include_examples 'preserves the stored upload'
  end

  context 'when the original cannot be stored' do
    let(:attempt) do
      lambda do
        sponsor.avatar = logo
        allow(sponsor.avatar).to receive(:store!).and_raise(IOError)
        sponsor.save!
      end
    end

    include_examples 'preserves the stored upload', IOError
  end
end
