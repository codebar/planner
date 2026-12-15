require 'rails_helper'

RSpec.describe AvatarUploader do
  {
    'bloomberg.png' => [178, 36],
    '8th-Light.png' => [56, 65]
  }.each do |filename, dimensions|
    it "preserves #{filename} and fits its thumbnail within 178 × 65 without distortion" do
      source = Rails.root.join('app/assets/images/sponsors', filename)
      uploader = described_class.new(Sponsor.new, :avatar)

      Dir.mktmpdir do |dir|
        [uploader, uploader.thumb].each do |image|
          image.root = dir
          image.enable_processing = true
        end
        source.open('rb') { |file| uploader.store!(file) }

        expect(File.binread(uploader.path)).to eq(source.binread)
        expect(MiniMagick::Image.new(uploader.thumb.path).dimensions).to eq(dimensions)
      end
    end
  end
end
