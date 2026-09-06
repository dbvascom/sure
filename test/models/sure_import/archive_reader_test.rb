require "test_helper"

class SureImport::ArchiveReaderTest < ActiveSupport::TestCase
  test "extracts the portable ndjson from a family export zip" do
    archive = Family::DataExporter.new(families(:dylan_family)).generate_export
    content = SureImport::ArchiveReader.read(archive.string, filename: "sure-export.zip")

    assert SureImport.valid_ndjson_first_line?(content)
    assert_includes content, '"type":"Account"'
  end

  test "rejects a zip without the portable ndjson" do
    archive = Zip::OutputStream.write_buffer do |zip|
      zip.put_next_entry("accounts.csv")
      zip.write("name")
    end

    assert_raises(SureImport::ArchiveReader::InvalidArchiveError) do
      SureImport::ArchiveReader.read(archive.string, filename: "incomplete.zip")
    end
  end
end
