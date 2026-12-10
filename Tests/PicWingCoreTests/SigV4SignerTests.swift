import XCTest
@testable import PicWingCore

final class SigV4SignerTests: XCTestCase {
    private func fixedDate() -> Date {
        Date(timeIntervalSince1970: 1_440_938_160)
    }

    private func emptyPayloadHash() -> String {
        SigV4Signer.sha256Hex(data: Data())
    }

    func testAWSOfficialIAMListUsersSignature() throws {
        let signer = SigV4Signer(
            accessKeyID: "AKIDEXAMPLE",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
            region: "us-east-1",
            service: "iam"
        )
        let url = URL(string: "https://iam.amazonaws.com/?Action=ListUsers&Version=2010-05-08")!
        let signature = try signer.sign(
            method: "GET",
            url: url,
            headers: ["content-type": "application/x-www-form-urlencoded; charset=utf-8"],
            payloadHash: emptyPayloadHash(),
            date: fixedDate()
        )

        let expectedCanonicalRequest = """
        GET
        /
        Action=ListUsers&Version=2010-05-08
        content-type:application/x-www-form-urlencoded; charset=utf-8
        host:iam.amazonaws.com
        x-amz-date:20150830T123600Z

        content-type;host;x-amz-date
        e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
        """
        XCTAssertEqual(signature.canonicalRequest, expectedCanonicalRequest)
        XCTAssertEqual(
            signature.stringToSign,
            """
            AWS4-HMAC-SHA256
            20150830T123600Z
            20150830/us-east-1/iam/aws4_request
            f536975d06c0309214f805bb90ccff089219ecd68b2577efef23edd43b7e1a59
            """
        )
        XCTAssertEqual(
            signature.authorizationHeader,
            "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/iam/aws4_request, SignedHeaders=content-type;host;x-amz-date, Signature=5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7"
        )
    }

    func testAWSTestSuiteGetVanillaVector() throws {
        let signer = SigV4Signer(
            accessKeyID: "AKIDEXAMPLE",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
            region: "us-east-1",
            service: "service"
        )
        let signature = try signer.sign(
            method: "GET",
            url: URL(string: "https://example.amazonaws.com/")!,
            payloadHash: emptyPayloadHash(),
            date: fixedDate()
        )
        XCTAssertEqual(signature.signedHeaders, "host;x-amz-date")
        XCTAssertEqual(
            signature.authorizationHeader,
            "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31"
        )
    }

    func testAWSTestSuiteCanonicalQuerySortingVector() throws {
        let signer = SigV4Signer(
            accessKeyID: "AKIDEXAMPLE",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
            region: "us-east-1",
            service: "service"
        )
        let signature = try signer.sign(
            method: "GET",
            url: URL(string: "https://example.amazonaws.com/?Param2=value2&Param1=value1")!,
            payloadHash: emptyPayloadHash(),
            date: fixedDate()
        )
        XCTAssertTrue(signature.canonicalRequest.contains("\nParam1=value1&Param2=value2\n"))
        XCTAssertEqual(
            signature.authorizationHeader,
            "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date, Signature=b97d918cfa904a5beff61c982a1b6f458b799221646efd99d3219ec94cdf2500"
        )
    }

    func testPayloadSHA256Vectors() {
        XCTAssertEqual(
            SigV4Signer.sha256Hex(data: Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            SigV4Signer.sha256Hex("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }
}
