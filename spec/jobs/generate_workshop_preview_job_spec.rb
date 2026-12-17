require 'rails_helper'

RSpec.describe GenerateWorkshopPreviewJob do
  let(:sponsor) { Fabricate(:sponsor) }
  let(:identity_context) { { sponsor_id: sponsor.id, upload_id: sponsor.avatar_upload_id } }

  around do |example|
    original = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    example.run
  ensure
    ActiveJob::Base.queue_adapter = original
  end

  before do
    described_class.queue_adapter = ActiveJob::Base.queue_adapter
    allow(Rails.error).to receive(:report).and_call_original
  end

  it 'queues the uploaded identity only after commit even with a subsequent edit in the transaction' do
    created = nil
    expect do
      Sponsor.transaction(requires_new: true) do
        created = sponsor
        sponsor.update!(name: 'Renamed')
        expect(enqueued_jobs).to be_empty
      end
    end.to have_enqueued_job(described_class).once
    expect(enqueued_jobs.first[:args]).to eq([created.id, created.avatar_upload_id])

    expect { sponsor.update!(name: 'Updated') }.not_to have_enqueued_job(described_class)
  end

  it 'does not enqueue rolled-back uploads' do
    expect do
      Sponsor.transaction(requires_new: true) do
        Sponsor.transaction(requires_new: true) { sponsor }
        raise ActiveRecord::Rollback
      end
    end.not_to have_enqueued_job(described_class)
  end

  it 'does not schedule a preview for a removal' do
    sponsor.remove_avatar = true
    expect { sponsor.save!(validate: false) }.not_to have_enqueued_job(described_class)
  end

  it 'retains a host and event venue upload and reports the identity when the queue fails' do
    host = Fabricate(:workshop).host
    event = Fabricate(:event, venue: host)
    error = IOError.new('queue unavailable')
    allow(described_class).to receive(:perform_later).and_raise(error)

    File.open(Rails.root.join('app/assets/images/sponsors/bloomberg.png')) { |file| host.update!(avatar: file) }
    expect(host.reload.avatar.read).to eq(File.binread(Rails.root.join('app/assets/images/sponsors/bloomberg.png')))
    expect(event.reload.venue.avatar.url).to eq(host.avatar.url)
    expect(host.workshop_preview_key).to be_nil
    context = { sponsor_id: host.id, upload_id: host.avatar_upload_id }
    expect(Rails.error).to have_received(:report).with(error, context:)
  end

  it 'reports a refused enqueue without failing the save' do
    allow(described_class).to receive(:perform_later).and_return(false)
    expect(sponsor.reload.avatar).to be_present
    error = an_instance_of(ActiveJob::EnqueueError)
    expect(Rails.error).to have_received(:report).with(error, context: identity_context)
  end

  it 'recovers from a transient processor failure without another upload' do
    host = Fabricate(:workshop).host
    event = Fabricate(:event, venue: host)
    original = host.avatar.read
    identity = host.avatar_upload_id
    allow(WorkshopPreviewProcessor).to receive(:call).and_raise(IOError)
    perform_enqueued_jobs(only: described_class)
    expect(host.reload.workshop_preview_key).to be_nil
    expect(event.reload.venue.avatar.read).to eq(original)
    expect(enqueued_jobs.size).to eq(1)
    expect(enqueued_jobs.first[:at]).to be_within(5).of(1.minute.from_now.to_f)

    allow(WorkshopPreviewProcessor).to receive(:call).and_call_original
    perform_enqueued_jobs(only: described_class)
    expect(host.reload.workshop_preview_key).to be_present
    expect(host.avatar_upload_id).to eq(identity)
    expect(host.avatar.read).to eq(original)
  end

  it 'does not trigger another retry cycle in Delayed Job after the final alert' do
    original = Delayed::Worker.delay_jobs
    Delayed::Worker.delay_jobs = true
    described_class.queue_adapter = :delayed_job
    allow(WorkshopPreviewProcessor).to receive(:call).and_raise(IOError)
    allow(Rollbar).to receive(:warning)
    worker = Delayed::Worker.new
    sponsor
    3.times do
      travel 2.minutes
      expect(worker.work_off(1)).to eq([1, 0])
    end
    expect(Delayed::Job.count).to eq(0)
    expect(Rollbar).to have_received(:warning).once
  ensure
    travel_back
    Delayed::Worker.delay_jobs = original
    described_class.queue_adapter = :test
  end

  it 'reports each processor failure and stops after three attempts' do
    error = IOError.new('processor unavailable')
    allow(WorkshopPreviewProcessor).to receive(:call).and_raise(error)
    sponsor
    allow(Rollbar).to receive(:warning)
    3.times { perform_enqueued_jobs(only: described_class) }
    expect(Rollbar).to have_received(:warning).with(
      'Workshop preview retries exhausted', **identity_context, error: 'IOError'
    ).once
    expect(enqueued_jobs).to be_empty
    expect(sponsor.reload.workshop_preview_key).to be_nil
    expect(Rails.error).to have_received(:report).with(error, context: identity_context).exactly(3).times
  end
end
