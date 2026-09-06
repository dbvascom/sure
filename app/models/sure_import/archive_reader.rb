require "zip"

class SureImport::ArchiveReader
  InvalidArchiveError = Class.new(StandardError)

  def self.read(content, filename:)
    return content unless File.extname(filename.to_s).downcase == ".zip" || content.start_with?("PK\x03\x04")

    extracted = nil
    Zip::File.open_buffer(StringIO.new(content)) do |archive|
      entry = archive.find_entry("all.ndjson")
      raise InvalidArchiveError, "The archive does not contain all.ndjson" unless entry
      raise InvalidArchiveError, "The archive data is too large" if entry.size > SureImport.max_ndjson_size

      extracted = entry.get_input_stream.read(SureImport.max_ndjson_size + 1)
      extracted = extracted.string if extracted.is_a?(StringIO)
      raise InvalidArchiveError, "The archive data is too large" if extracted.bytesize > SureImport.max_ndjson_size
    end
    extracted
  rescue Zip::Error => error
    raise InvalidArchiveError, error.message
  end
end
