import XCTest
@testable import QuickRecorderRS

final class ModelsTests: XCTestCase {
    func testFormatDuration() {
        XCTAssertEqual(formatDuration(0), "00:00")
        XCTAssertEqual(formatDuration(65), "01:05")
        XCTAssertEqual(formatDuration(3661), "01:01:01")
    }

    func testDecodeArchInfo() throws {
        let json = """
        {
          "arch": "x86_64",
          "arch_label": "Intel (x86_64)",
          "cpu_brand": "Intel Core i9",
          "os_version": "26.6.1",
          "logical_cores": 16,
          "is_rosetta": false,
          "preferred_codec": "h264",
          "supports_hardware_hevc_alpha": false,
          "supports_prores_hardware": false,
          "supports_presenter_overlay": true,
          "supported_codecs": ["h264", "hevc"]
        }
        """.data(using: .utf8)!
        let info = try JSONDecoder().decode(ArchInfo.self, from: json)
        XCTAssertEqual(info.arch, "x86_64")
        XCTAssertEqual(info.preferredCodec, "h264")
    }
}
