require 'rails_helper'

RSpec.describe WorkshopPreviewPublisher do
  let(:sponsor) { Fabricate(:sponsor) }
  let(:upload_id) { sponsor.avatar_upload_id }

  def publish
    described_class.call(sponsor.id, upload_id)
  end

  def before_first_publication(&interleave)
    allow(WorkshopPreviewUploader).to receive(:new).and_wrap_original do |build, record|
      first = build.call(record)
      allow(WorkshopPreviewUploader).to receive(:new).and_call_original
      pause_after_store(first, &interleave)
      first
    end
  end

  def pause_after_store(uploader)
    allow(uploader).to receive(:store!).and_wrap_original do |store, *args|
      store.call(*args).tap { yield uploader }
    end
  end

  it 'ignores stale uploads and missing sponsors' do
    allow(WorkshopPreviewProcessor).to receive(:call).and_call_original
    expect(described_class.call(sponsor.id, SecureRandom.uuid)).to eq(:stale)
    expect(described_class.call(-1, upload_id)).to eq(:stale)
    sponsor.update_columns(avatar: nil)
    expect(publish).to eq(:stale)
    expect(WorkshopPreviewProcessor).not_to have_received(:call)
    expect(sponsor.reload.workshop_preview_key).to be_nil
  end

  it 'does not publish an invalid public image and removes only that attempt' do
    before_first_publication { |image| File.binwrite(image.path, 'not a PNG') }
    expect { publish }.to raise_error(WorkshopPreviewPublisher::VerificationError)
    expect(sponsor.reload.workshop_preview_key).to be_nil
    expect(Dir.glob(Rails.public_path.join("uploads/workshop_previews/#{sponsor.id}/#{upload_id}/*.png"))).to be_empty
  end

  it 'removes an unpublished attempt when the public server returns 503' do
    path = nil
    before_first_publication do |image|
      path = image.path
      image.asset_host = 'https://storage.example.org'
      stub_request(:get, image.url).to_return(status: 503)
    end
    expect { publish }.to raise_error(Net::HTTPFatalError)
    expect(sponsor.reload.workshop_preview_key).to be_nil
    expect(File.exist?(path)).to be(false)
  end

  it 'reports the database failure when the key was not written' do
    path = nil
    before_first_publication { |image| path = image.path }
    allow(Sponsor).to receive(:where).and_wrap_original do |query, *args|
      query.call(*args).tap { |scope| allow(scope).to receive(:update_all).and_raise(ActiveRecord::StatementInvalid) }
    end
    expect { publish }.to raise_error(ActiveRecord::StatementInvalid)
    expect(sponsor.reload.workshop_preview_key).to be_nil
    expect(File.exist?(path)).to be(false)
  end

  it 'keeps the file if the database cannot confirm the outcome' do
    path = nil
    before_first_publication do |image|
      path = image.path
      allow(Sponsor).to receive(:where).and_raise(ActiveRecord::ConnectionNotEstablished)
      allow(Sponsor).to receive(:lock).and_raise(ActiveRecord::ConnectionNotEstablished)
    end
    expect { publish }.to raise_error(ActiveRecord::ConnectionNotEstablished)
    expect(File.exist?(path)).to be(true)
  end

  it 'retains a verified image if the database response is lost after publication' do
    allow(Sponsor).to receive(:where).and_wrap_original do |query, *args|
      query.call(*args).tap do |scope|
        allow(scope).to receive(:update_all).and_wrap_original do |write, *values|
          write.call(*values)
          raise ActiveRecord::StatementInvalid
        end
      end
    end
    publish
    expect(sponsor.reload.workshop_preview_key).to be_present
    expect(WorkshopPreviewUploader.new(sponsor).published?).to be(true)
  end

  shared_examples 'only the winner is published' do
    it 'keeps the winning path, bytes and key when the first attempt resumes' do
      losing_path = winning_path = winning_bytes = winning_key = nil
      before_first_publication do |image|
        losing_path = image.path
        compete.call
        winning_key = sponsor.reload.workshop_preview_key
        winning_path = Rails.public_path.join('uploads/workshop_previews', sponsor.id.to_s,
                                              sponsor.avatar_upload_id, winning_key)
        winning_bytes = winning_path.binread
      end

      expect(publish).to eq(:stale)

      expect(losing_path).not_to eq(winning_path.to_s)
      expect(sponsor.reload.workshop_preview_key).to eq(winning_key)
      expect(winning_path.binread).to eq(winning_bytes)
      expect(File.exist?(losing_path)).to be(false)
    end
  end

  context 'when a replacement publishes during backfill' do
    let(:compete) do
      lambda do
        File.open(Rails.root.join('app/assets/images/sponsors/8th-Light.png')) { |file| sponsor.update!(avatar: file) }
        described_class.call(sponsor.id, sponsor.avatar_upload_id)
      end
    end

    include_examples 'only the winner is published'
  end

  context 'when two jobs race for one upload' do
    let(:compete) { -> { publish } }

    include_examples 'only the winner is published'
  end
end
