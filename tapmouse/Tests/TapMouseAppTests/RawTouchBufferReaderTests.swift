import XCTest

// RawTouchBufferReader được biên dịch trực tiếp vào target (định nghĩa trong RawTouchCBridge.swift).

// MARK: - RawTouchBufferReaderTests

final class RawTouchBufferReaderTests: XCTestCase {
    // MARK: - Helpers

    /// Kích thước stride thực tế của MTContact (phụ thuộc layout memory).
    private let contactStride = MemoryLayout<MTContact>.stride

    /// Tạo buffer với `count` contacts, mỗi contact có frame=0, normalizedX, normalizedY.
    /// Identifier tăng dần từ 0.
    private func makeBuffer(contacts: [(x: Float, y: Float)]) -> (ptr: UnsafeMutableRawPointer, size: Int) {
        let count = contacts.count
        let size = count * contactStride
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: size)

        for (index, contact) in contacts.enumerated() {
            let base = index * contactStride
            // frame field (offset 0, Int32)
            ptr.storeBytes(of: Int32(0), toByteOffset: base + 0, as: Int32.self)
            // identifier field (offset 24, Int32)
            ptr.storeBytes(of: Int32(index), toByteOffset: base + 24, as: Int32.self)
            // normalizedPosition.x (offset 32, Float)
            ptr.storeBytes(of: contact.x, toByteOffset: base + 32, as: Float.self)
            // normalizedPosition.y (offset 36, Float)
            ptr.storeBytes(of: contact.y, toByteOffset: base + 36, as: Float.self)
        }

        return (ptr, size)
    }

    // MARK: - Đọc 1 contact

    func testReadPoints_singleContact_returnsCorrectPosition() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.3)])
        defer { ptr.deallocate() }

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(Int(points[0].id), 0)
        XCTAssertEqual(points[0].position.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(points[0].position.y, 0.3, accuracy: 0.001)
    }

    // MARK: - Đọc nhiều contacts

    func testReadPoints_multipleContacts_correctCount() {
        let contacts: [(x: Float, y: Float)] = [
            (0.2, 0.5),
            (0.4, 0.5),
            (0.6, 0.5)
        ]
        let (ptr, _) = makeBuffer(contacts: contacts)
        defer { ptr.deallocate() }

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 3)
        XCTAssertEqual(points.count, 3)
    }

    func testReadPoints_multipleContacts_correctPositions() {
        let contacts: [(x: Float, y: Float)] = [
            (0.2, 0.8),
            (0.5, 0.5)
        ]
        let (ptr, _) = makeBuffer(contacts: contacts)
        defer { ptr.deallocate() }

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 2)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points[0].position.x, 0.2, accuracy: 0.001)
        XCTAssertEqual(points[0].position.y, 0.8, accuracy: 0.001)
        XCTAssertEqual(points[1].position.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(points[1].position.y, 0.5, accuracy: 0.001)
    }

    // MARK: - Toạ độ hợp lệ: 0.0 đến 1.0

    func testReadPoints_boundaryCoordinates_accepted() {
        let contacts: [(x: Float, y: Float)] = [
            (0.0, 0.0),
            (1.0, 1.0)
        ]
        let (ptr, _) = makeBuffer(contacts: contacts)
        defer { ptr.deallocate() }

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 2)
        XCTAssertEqual(points.count, 2)
    }

    // MARK: - Toạ độ ngoài phạm vi bị lọc ra

    func testReadPoints_outOfRangeCoordinates_filtered() {
        // Tạo contact với toạ độ NaN (không hợp lệ).
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        // Ghi đè normalizedX bằng NaN.
        ptr.storeBytes(of: Float.nan, toByteOffset: 32, as: Float.self)

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        // NaN không phải finite → bị lọc ra.
        XCTAssertEqual(points.count, 0, "Toạ độ NaN phải bị lọc")
    }

    func testReadPoints_negativeCoordinateBelowThreshold_filtered() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        // Ghi đè với giá trị < -0.05 (ngoài isPlausibleCoordinate).
        ptr.storeBytes(of: Float(-0.1), toByteOffset: 32, as: Float.self)

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        XCTAssertEqual(points.count, 0, "Toạ độ < -0.05 phải bị lọc")
    }

    func testReadPoints_coordinateAbove15_filtered() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        // Ghi đè với giá trị > 1.5.
        ptr.storeBytes(of: Float(2.0), toByteOffset: 32, as: Float.self)

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        XCTAssertEqual(points.count, 0, "Toạ độ > 1.5 phải bị lọc")
    }

    // MARK: - Giá trị biên hợp lệ: -0.05 và 1.5

    func testReadPoints_minusZeroZeroFive_accepted() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        ptr.storeBytes(of: Float(-0.05), toByteOffset: 32, as: Float.self)
        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        XCTAssertEqual(points.count, 1, "-0.05 là biên hợp lệ")
    }

    func testReadPoints_oneFive_accepted() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        ptr.storeBytes(of: Float(1.5), toByteOffset: 32, as: Float.self)
        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1)
        XCTAssertEqual(points.count, 1, "1.5 là biên hợp lệ")
    }

    // MARK: - count = 0

    func testReadPoints_zeroCount_returnsEmpty() {
        let (ptr, _) = makeBuffer(contacts: [(x: 0.5, y: 0.5)])
        defer { ptr.deallocate() }

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 0)
        XCTAssertTrue(points.isEmpty)
    }

    // MARK: - Identifier (finger ID) được đọc đúng

    func testReadPoints_fingerIdCorrect() {
        let contacts: [(x: Float, y: Float)] = [
            (0.3, 0.5),
            (0.7, 0.5)
        ]
        let (ptr, _) = makeBuffer(contacts: contacts)
        defer { ptr.deallocate() }

        // Ghi identifier tùy chỉnh.
        ptr.storeBytes(of: Int32(42), toByteOffset: 24, as: Int32.self)
        ptr.storeBytes(of: Int32(99), toByteOffset: contactStride + 24, as: Int32.self)

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 2)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points[0].id, 42)
        XCTAssertEqual(points[1].id, 99)
    }
}
