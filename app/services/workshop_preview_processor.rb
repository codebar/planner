class WorkshopPreviewProcessor
  def self.call(path)
    new(path).call
  end

  def initialize(path)
    @frame = "#{path}[0]"
  end

  def call
    MiniMagick.convert do |image|
      image << @frame
      image.coalesce.colorspace('sRGB').filter('Lanczos').resize('1080x1080')
      image.background(background).gravity('center').extent('1200x1200')
      image.alpha('remove').alpha('off').strip
      image << 'PNG24:-'
    end
  end

  private

  def background
    visible = light = 0
    pixels.each_byte.each_slice(4) do |red, green, blue, alpha|
      next if alpha.to_i < 128

      visible += 1
      light += 1 if grayscale(red, green, blue) >= 230
    end
    visible.positive? && light * 10 >= visible * 9 ? '#202124' : '#ffffff'
  end

  def grayscale(red, green, blue)
    # Match the fixed-point Pillow L conversion used for the Slack comparisons.
    (19_595 * red + 38_470 * green + 7471 * blue + 32_768) >> 16
  end

  def pixels
    MiniMagick.convert do |image|
      image << @frame
      image.coalesce.colorspace('sRGB').depth(8)
      image << 'rgba:-'
    end
  end
end
