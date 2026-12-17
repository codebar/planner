require 'rails_helper'

RSpec.describe WorkshopPreviewMaintenance do
  let(:sponsor) { Fabricate(:sponsor) }

  def legacy
    sponsor.update_columns(avatar_upload_id: nil)
    sponsor
  end

  def run_write
    described_class.call(write: true)
  end

  it 'counts legacy and pending uploads without assigning IDs or storing images by default' do
    legacy
    pending = Fabricate(:sponsor)
    allow(WorkshopPreviewProcessor).to receive(:call).and_call_original
    expect(described_class.call).to include(legacy: 1, missing: 1)
    expect(WorkshopPreviewProcessor).not_to have_received(:call)
    expect(sponsor.reload.avatar_upload_id).to be_nil
    expect(pending.reload.workshop_preview_key).to be_nil
  end

  it 'preserves source, thumbnail, and timestamps on backfill and a repeat run' do
    file = Rack::Test::UploadedFile.new(Rails.root.join('app/assets/images/sponsors/bloomberg.png'), 'image/png')
    sponsor.avatar = file
    sponsor.avatar.thumb.enable_processing = true
    sponsor.avatar.thumb.cache!(file)
    sponsor.save!
    legacy
    original = File.binread(sponsor.avatar.path)
    thumb = File.binread(sponsor.avatar.thumb.path)
    updated = sponsor.reload.updated_at

    expect(run_write).to include(published: 1)
    key = sponsor.reload.workshop_preview_key
    expect([key, sponsor.avatar_upload_id]).to all(be_present)
    allow(WorkshopPreviewProcessor).to receive(:call).and_call_original
    expect(run_write).to include(valid: 1)
    expect(WorkshopPreviewProcessor).not_to have_received(:call)
    expect(sponsor.reload.workshop_preview_key).to eq(key)
    expect(sponsor.updated_at).to eq(updated)
    expect(File.binread(sponsor.avatar.path)).to eq(original)
    expect(File.binread(sponsor.avatar.thumb.path)).to eq(thumb)
  end

  it 'does not claim a legacy upload if another writer assigned an ID or changed the filename' do
    record = legacy
    other_id = SecureRandom.uuid
    Sponsor.where(id: record.id).update_all(avatar_upload_id: other_id)
    expect(described_class.new(write: true).process(record)).to eq(:stale)
    expect(sponsor.reload.avatar_upload_id).to eq(other_id)
    legacy
    Sponsor.where(id: record.id).update_all(avatar: 'changed.png')
    expect(described_class.new(write: true).process(record)).to eq(:stale)
    expect(sponsor.reload.avatar_upload_id).to be_nil
  end

  it 'recovers missed jobs and repairs broken previews at new paths' do
    id = sponsor.avatar_upload_id
    expect(run_write).to include(published: 1)
    key = sponsor.reload.workshop_preview_key
    path = Rails.public_path.join('uploads/workshop_previews', sponsor.id.to_s, id, key)
    File.binwrite(path, 'corrupt')
    expect(described_class.call).to include(broken: 1)
    expect(sponsor.reload.workshop_preview_key).to eq(key)
    expect(run_write).to include(published: 1)
    expect(sponsor.reload.workshop_preview_key).not_to eq(key)
    expect(sponsor.avatar_upload_id).to eq(id)
    expect(path.binread).to eq('corrupt')
    expect(described_class.call).to include(valid: 1)
  end

  it 'reports an invalid source and continues to the next sponsor' do
    File.binwrite(sponsor.avatar.path, 'invalid image')
    valid = Fabricate(:sponsor)
    result = nil
    expect { result = run_write }.to output(/sponsor_id=#{sponsor.id} upload_id=#{sponsor.avatar_upload_id}/).to_stderr
    expect(result).to include(failed: 1, published: 1)
    expect(sponsor.reload.workshop_preview_key).to be_nil
    expect(valid.reload.workshop_preview_key).to be_present
  end
end
