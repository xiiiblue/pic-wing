import Foundation
import XCTest
@testable import PicWingCore

/// 所有域名解析和传输均使用离线替身，子进程只运行本机的sleep和printf。
final class MarkdownRemoteImageTests: XCTestCase {
    private let imageURL = URL(string: "https://source.example.org/image.png")!

    private actor Requests {
        private(set) var addresses: [String] = []
        func record(_ target: RemoteImageLoader.Target) { addresses.append(target.address) }
    }

    private func expectError(_ expected: RemoteImageError, operation: () async throws -> Data) async {
        do {
            _ = try await operation()
            XCTFail("预期下载失败")
        } catch {
            XCTAssertEqual(error as? RemoteImageError, expected)
        }
    }

    func testFallsBackToAnotherCheckedAddressWithoutChangingHost() async throws {
        let requests = Requests()
        let output = try await RemoteImageLoader.load(imageURL, resolve: { host in
            XCTAssertEqual(host, "source.example.org")
            return ["127.0.0.1", "1.1.1.1", "1.1.1.1", "10.0.0.1", "2606:4700::1111"]
        }) { target in
            await requests.record(target)
            XCTAssertEqual(target.url.host, "source.example.org")
            XCTAssertEqual(target.port, 443)
            if target.address == "1.1.1.1" { throw RemoteImageError.connectionFailed }
            return .image(Data([1, 2]))
        }
        XCTAssertEqual(output, Data([1, 2]))
        let attempts = await requests.addresses
        XCTAssertEqual(attempts, ["1.1.1.1", "2606:4700::1111"])
    }

    func testValidatesEveryRedirectAndRejectsHTTPSDowngrade() async throws {
        let requests = Requests()
        let privateDestination = try XCTUnwrap(URL(string: "https://other.example.org/pic"))
        await expectError(.nonPublicAddress) {
            try await RemoteImageLoader.load(imageURL, resolve: { host in
                host == "source.example.org" ? ["1.1.1.1"] : ["127.0.0.1"]
            }) { target in
                await requests.record(target)
                return .redirect(privateDestination)
            }
        }
        let attempts = await requests.addresses
        XCTAssertEqual(attempts, ["1.1.1.1"])
        let insecure = try XCTUnwrap(URL(string: "http://other.example.org/pic"))
        await expectError(.invalidRedirect) {
            try await RemoteImageLoader.load(imageURL, resolve: { _ in ["1.1.1.1"] }) { _ in
                .redirect(insecure)
            }
        }
        let loop = imageURL
        await expectError(.invalidRedirect) {
            try await RemoteImageLoader.load(loop, resolve: { _ in ["1.1.1.1"] }) { _ in .redirect(loop) }
        }
    }

    func testReportsTransferTimeoutAndStopsOnSizeLimit() async {
        await expectError(.timeout) {
            try await RemoteImageLoader.load(imageURL, resolve: { _ in ["1.1.1.1"] }) { _ in
                throw RemoteImageError.timeout
            }
        }
        let requests = Requests()
        await expectError(.imageTooLarge) {
            try await RemoteImageLoader.load(imageURL, maximumBytes: 2, resolve: { _ in ["1.1.1.1", "8.8.8.8"] }) {
                await requests.record($0)
                return .image(Data([1, 2, 3]))
            }
        }
        let attempts = await requests.addresses
        XCTAssertEqual(attempts, ["1.1.1.1"])
    }

    func testSlowResolverTimesOutWithoutFetching() async {
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        await expectError(.resolutionTimeout) {
            try await RemoteImageLoader.load(imageURL, resolutionTimeout: 0.04, resolve: { _ in
                _ = gate.wait(timeout: .now() + 2)
                return ["1.1.1.1"]
            }) { _ in
                XCTFail("解析超时后不能发起下载")
                return .image(Data())
            }
        }
    }

    func testCancellingWhileResolvingDoesNotStartTransfer() async {
        let started = expectation(description: "已开始解析")
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let url = imageURL
        let task = Task {
            try await RemoteImageLoader.load(url, resolve: { _ in
                started.fulfill()
                _ = gate.wait(timeout: .now() + 2)
                return ["1.1.1.1"]
            }) { _ in
                XCTFail("取消后不能发起下载")
                return .image(Data())
            }
        }
        await fulfillment(of: [started], timeout: 1)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("应取消域名解析")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testReaderRejectsOversizedPipeEvenWithoutContentLength() async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/printf")
        process.arguments = ["abcd"]
        await expectError(.imageTooLarge) {
            try await RemoteImageLoader.readBody(from: process, maximumBytes: 3)
        }
        XCTAssertFalse(process.isRunning)
    }

    func testCancelClosesPipeAndReapsChildProcess() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["5"]
        let task = Task { try await RemoteImageLoader.readBody(from: process, maximumBytes: 2) }
        defer { task.cancel() }
        for _ in 0..<100 where !process.isRunning {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(process.isRunning)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("应取消子进程")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertFalse(process.isRunning)
        XCTAssertEqual(process.terminationReason, .uncaughtSignal)
    }
}
