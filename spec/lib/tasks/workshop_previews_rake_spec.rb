require 'rails_helper'

RSpec.describe 'rake workshop_previews:backfill', type: :task do
  let(:sponsor) { Fabricate(:sponsor) }
  let(:audit) { Rake::Task['workshop_previews:audit'] }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('EXECUTE').and_return(nil)
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return(nil)
  end

  it 'defaults to a dry run and fails a read-only audit for an unpublished logo' do
    sponsor
    expect { task.execute }.to output(/DRY RUN.*missing=1/).to_stdout
    expect { audit.execute }.to raise_error(SystemExit) { |e| expect(e.status).not_to eq(0) }
      .and output(/missing=1/).to_stdout
      .and output(/sponsor_id=#{sponsor.id}/).to_stderr
    expect(sponsor.reload.workshop_preview_key).to be_nil
  end

  it 'supports a targeted retry, a full write and a clean audit' do
    other = Fabricate(:sponsor)
    allow(ENV).to receive(:[]).with('EXECUTE').and_return('1')
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return(sponsor.id.to_s)
    expect { task.execute }.to output(/published=1/).to_stdout
    expect(sponsor.reload.workshop_preview_key).to be_present
    expect(other.reload.workshop_preview_key).to be_nil
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return(nil)
    expect { task.execute }.to output(/published=1/).to_stdout
    expect { audit.execute }.to output(/valid=2/).to_stdout
  end

  it 'fails a targeted audit when the public file is missing' do
    sponsor.update_columns(workshop_preview_key: 'gone.png')
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return(sponsor.id.to_s)
    expect { audit.execute }.to raise_error(SystemExit) { |e| expect(e.status).not_to eq(0) }
      .and output(/broken=1/).to_stdout
      .and output(/sponsor_id=#{sponsor.id} .*status=broken/).to_stderr
  end

  it 'fails if the requested sponsor has no logo' do
    sponsor.update_columns(avatar: nil)
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return(sponsor.id.to_s)
    expect { task.execute }.to raise_error(SystemExit) { |e| expect(e.status).not_to eq(0) }
      .and output(/No matching sponsor logo/).to_stderr
      .and output(/DRY RUN/).to_stdout
  end

  it 'rejects a malformed sponsor filter before any writes' do
    allow(ENV).to receive(:[]).with('SPONSOR_ID').and_return('all')
    allow(ENV).to receive(:[]).with('EXECUTE').and_return('1')
    expect { task.execute }.to raise_error(ArgumentError)
  end

  it 'reports a stale upload and exits with a failure' do
    allow(ENV).to receive(:[]).with('EXECUTE').and_return('1')
    allow(WorkshopPreviewPublisher).to receive(:call).with(sponsor.id, sponsor.avatar_upload_id).and_return(:stale)
    expect { task.execute }.to raise_error(SystemExit) { |e| expect(e.status).not_to eq(0) }
      .and output(/stale=1/).to_stdout
      .and output(/sponsor_id=#{sponsor.id} .*status=stale/).to_stderr
  end

  it 'exits with a failure if a source cannot be read' do
    File.delete(sponsor.avatar.path)
    allow(ENV).to receive(:[]).with('EXECUTE').and_return('1')
    expect { task.execute }.to raise_error(SystemExit) { |e| expect(e.status).not_to eq(0) }
      .and output(/failed=1/).to_stdout
      .and output(/sponsor_id=#{sponsor.id} upload_id=#{sponsor.avatar_upload_id}/).to_stderr
  end
end
