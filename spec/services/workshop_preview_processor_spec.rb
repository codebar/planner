require 'rails_helper'

RSpec.describe WorkshopPreviewProcessor do
  def render(extension, *args)
    Tempfile.create(['logo', ".#{extension}"]) do |file|
      MiniMagick.convert { |cmd| cmd.merge! args; cmd << file.path }
      png = described_class.call(file.path)
      expect_rgb_png(png)
      MiniMagick.convert(stdin: png) { |cmd| cmd << 'png:-' << 'rgb:-' }
    end
  end

  def expect_rgb_png(png)
    expect(png.start_with?("\x89PNG\r\n\x1A\n".b)).to be(true)
    expect(png.byteslice(16, 10).unpack('NNCC')).to eq([1200, 1200, 8, 2])
  end

  def pixel(column, row)
    pixels.byteslice((1200 * row + column) * 3, 3).unpack('C3')
  end

  context 'with a wide dark mark on transparency' do
    let(:pixels) do
      render('png', '-size', '400x100', 'xc:none', '-fill', 'black', '-draw', 'polygon 0,0 399,0 399,99 0,99 200,50')
    end

    it 'centres the enlarged mark on white inside the 60 pixel inset' do
      expect(pixel(59, 600)).to eq([255, 255, 255])
      expect(pixel(600, 465)).to eq([0, 0, 0])
      expect(pixel(1139, 734)).to eq([0, 0, 0])
      expect(pixel(1140, 600)).to eq([255, 255, 255])
      expect(pixel(600, 464)).to eq([255, 255, 255])
      expect(pixel(600, 735)).to eq([255, 255, 255])
    end
  end

  context 'with a portrait JPEG' do
    let(:pixels) { render('jpg', '-size', '600x1200', 'xc:black') }

    it 'reduces the logo to 540 by 1080 without clipping' do
      expect(pixel(329, 600)).to eq([255, 255, 255])
      expect(pixel(330, 60)).to eq([0, 0, 0])
      expect(pixel(869, 1139)).to eq([0, 0, 0])
      expect(pixel(870, 600)).to eq([255, 255, 255])
      expect(pixel(600, 1140)).to eq([255, 255, 255])
    end
  end

  context 'with transparent surroundings and a light mark' do
    let(:pixels) { render('png', '-size', '100x100', 'xc:none', '-fill', 'white', '-draw', 'circle 50,50 50,20') }

    it 'ignores transparent pixels and uses a contrasting dark matte' do
      expect(pixel(600, 600)).to eq([255, 255, 255])
      expect(pixel(100, 100)).to eq([32, 33, 36])
    end
  end

  [9, 8].each do |light_pixels|
    context "with #{light_pixels} light pixels out of ten visible pixels" do
      let(:pixels) do
        render('png', '-size', '10x1', 'xc:#e5e5e5', '-fill', '#e6e6e6', '-draw', "rectangle 0,0 #{light_pixels - 1},0")
      end

      it 'uses the dark background only from 90 percent light pixels' do
        expect(pixel(0, 0)).to eq(light_pixels == 9 ? [32, 33, 36] : [255, 255, 255])
      end
    end
  end

  context 'without any visible pixels' do
    let(:pixels) { render('png', '-size', '40x40', 'xc:none') }

    it 'keeps the white default background' do
      expect(pixels).to eq("\xff".b * (1200 * 1200 * 3))
    end
  end

  context 'with an animated GIF' do
    let(:pixels) { render('gif', '-size', '100x100', 'xc:red', 'xc:blue') }

    it 'only shows the first frame' do
      expect(pixels.bytesize).to eq(1200 * 1200 * 3)
      expect(pixel(600, 600)).to eq([255, 0, 0])
    end
  end
end
