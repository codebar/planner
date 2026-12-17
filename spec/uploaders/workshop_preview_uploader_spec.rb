require 'rails_helper'

RSpec.describe WorkshopPreviewUploader do
  let(:sponsor) { Fabricate(:sponsor) }
  let(:uploader) { described_class.new(sponsor) }
  let(:url) { 'https://storage.example.org/logo.png' }
  let(:png) { MiniMagick.convert { |cmd| cmd.size('1200x1200') << 'xc:red' << 'PNG24:-' } }

  before do
    sponsor.update_columns(workshop_preview_key: 'logo.png')
    allow(uploader).to receive(:url).and_return(url)
  end

  it 'fetches the public PNG without credentials' do
    request = stub_request(:get, url).with { |req| !req.headers.key?('Authorization') }
                                     .to_return(body: png, headers: { 'Content-Type' => 'image/png' })
    expect(uploader.published?).to be(true)
    expect(request).to have_been_requested.once
  end

  it 'rejects missing, truncated, incorrectly sized and incorrectly labelled responses' do
    wrong_size = MiniMagick.convert { |cmd| cmd.size('60x60') << 'xc:black' << 'PNG24:-' }
    stub_request(:get, url).to_return(
      { status: 404 },
      { body: png.byteslice(0, 100), headers: { 'Content-Type' => 'image/png' } },
      { body: wrong_size, headers: { 'Content-Type' => 'image/png' } },
      { body: png, headers: { 'Content-Type' => 'image/jpeg' } }
    )
    4.times { expect(uploader.published?).to be(false) }
  end

  it 'distinguishes a server outage from a broken preview' do
    stub_request(:get, url).to_return(status: 503)
    expect { uploader.published? }.to raise_error(Net::HTTPFatalError)
  end
end
