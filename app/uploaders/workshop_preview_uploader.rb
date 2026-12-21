require 'net/http'

class WorkshopPreviewUploader < CarrierWave::Uploader::Base
  def store_dir
    "uploads/workshop_previews/#{model.id}/#{model.avatar_upload_id}"
  end

  def published?
    return false if model.workshop_preview_key.blank?

    retrieve_from_store!(model.workshop_preview_key)
    verified?
  end

  def verified?
    bytes = public_bytes
    return false if bytes.blank?

    MiniMagick.convert(stdin: bytes) do |image|
      image << '-regard-warnings' << 'png:-'
      image.format('%m %wx%h') << 'info:'
    end == 'PNG 1200x1200'
  rescue MiniMagick::Error, Errno::ENOENT
    false
  end

  private

  def public_bytes
    uri = URI.parse(url)
    return File.binread(Rails.public_path.join(uri.path.delete_prefix('/'))) if uri.relative?

    response = fetch(uri)
    return if response.code == '404'

    response.value
    response.body if response.content_type == 'image/png'
  end

  def fetch(uri)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 5, read_timeout: 15) do |http|
      http.get(uri.request_uri)
    end
  end
end
