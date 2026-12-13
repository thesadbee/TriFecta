import Foundation
import XCTest
@testable import TriFectaSettingsCore

final class ReleaseCheckTests: XCTestCase {
  func testCompareVersions() {
    XCTAssertTrue(ReleaseCheck.isNewer(current: "1.1.7", latest: "v1.1.10"))
    XCTAssertFalse(ReleaseCheck.isNewer(current: "1.1.7", latest: "v1.1.7"))
    XCTAssertFalse(ReleaseCheck.isNewer(current: "1.1", latest: "v1.1.0"))
    XCTAssertFalse(ReleaseCheck.isNewer(current: "1.1.7", latest: "win-v1.1.8"))
    XCTAssertFalse(ReleaseCheck.isNewer(current: "未知", latest: "v1.1.8"))
  }

  func testInstalledVersionExcludesBuildNumber() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try PropertyListEncoder().encode(["CFBundleShortVersionString": "1.1.7", "CFBundleVersion": "42"]).write(to: file)
    XCTAssertEqual(ReleaseCheck.installedVersion(at: file), "1.1.7")
  }

  func testLimitedAPIUsesWebRedirect() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [LimitedAPI.self]
    let session = URLSession(configuration: config)
    let tag = try await ReleaseCheck.latest(repo: "thesadbee/TriFecta", session: session)
    XCTAssertEqual(tag, "v1.1.8")
    do {
      _ = try await ReleaseCheck.latest(repo: "other/project", session: session)
      XCTFail("应拒绝其他仓库的重定向")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .badServerResponse)
    }
  }
}

private final class LimitedAPI: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let api = request.url?.host == "api.github.com"
    let url = api ? request.url! : URL(string: "https://github.com/thesadbee/TriFecta/releases/tag/v1.1.8")!
    let response = HTTPURLResponse(url: url, statusCode: api ? 403 : 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
