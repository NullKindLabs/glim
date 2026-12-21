#if !STANDALONE
import XCTest
@testable import Glim
#endif

extension GlimTests {
    func testCapabilities() {
        let full = "(prot(monitor)type(LCD)model(U2723QE)cmds(01 02 03)vcp(10 12 14(01 02 0B) 60(11 12) FD FF)mccs_ver(2.1))"
        XCTAssertEqual(
            Capabilities.parse(full),
            [
                0x10: [],
                0x12: [],
                0x14: [0x01, 0x02, 0x0B],
                0x60: [0x11, 0x12],
                0xFD: [],
                0xFF: []
            ]
        )

        let spacedAndLowercase = "  VCP (\n\t00  14 ( 0a\t0b\r\n0c )60(11 12)fd  ff  ) "
        XCTAssertEqual(
            Capabilities.parse(spacedAndLowercase),
            [
                0x00: [],
                0x14: [0x0A, 0x0B, 0x0C],
                0x60: [0x11, 0x12],
                0xFD: [],
                0xFF: []
            ]
        )

        XCTAssertEqual(Capabilities.parse(""), [:])
        XCTAssertEqual(Capabilities.parse("   \n\t "), [:])
        XCTAssertEqual(Capabilities.parse("(prot(monitor)type(LCD)cmds(01 02))"), [:])
        XCTAssertEqual(Capabilities.parse("vcp()"), [:])
        XCTAssertEqual(Capabilities.parse("vcp(   )"), [:])

        XCTAssertEqual(Capabilities.parse("(model(vcp(10))myvcp(12)vcp2(14))"), [:])
        XCTAssertEqual(
            Capabilities.parse("(model(vcp(10))vcp(12))"),
            [0x12: []]
        )

        XCTAssertEqual(Capabilities.parse("vcp("), [:])
        XCTAssertEqual(Capabilities.parse("vcp(10 12"), [:])
        XCTAssertEqual(Capabilities.parse("vcp(10 14(01 02"), [:])
        XCTAssertEqual(Capabilities.parse("(prot(monitor"), [:])
        XCTAssertEqual(Capabilities.parse("(prot(monitor)vcp(10 12"), [:])

        XCTAssertEqual(
            Capabilities.parse("(prot(monitor)vcp(10 12)cmds(01"),
            [0x10: [], 0x12: []]
        )

        let malformed = "vcp(1 A 001 100 FFF 0x10 -01 GG 10,12 100(01 02) (03) 10 14(01 100 ZZ 0B) 16(01 02(03)) FF)"
        XCTAssertEqual(
            Capabilities.parse(malformed),
            [
                0x10: [],
                0x14: [0x01, 0x0B],
                0xFF: []
            ]
        )
        XCTAssertEqual(Capabilities.parse("vcp(100 1000 GG 0x10)"), [:])

        XCTAssertEqual(
            Capabilities.parse("vcp(14(01 02 01) 14(02 03) 14 10 10)"),
            [
                0x14: [0x01, 0x02, 0x03],
                0x10: []
            ]
        )
    }
}
