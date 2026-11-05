import Testing

@Suite("GainKernel Tests")
struct GainKernelTests {
    // MARK: - inputIndex mapping

    @Test("inputIndex: equal counts returns outputIndex directly")
    func inputIndexEqualCounts() {
        // inputCount == outputCount: passthrough mapping
        #expect(GainKernel.inputIndex(inputCount: 2, outputCount: 2, outputIndex: 0) == 0)
        #expect(GainKernel.inputIndex(inputCount: 2, outputCount: 2, outputIndex: 1) == 1)
        #expect(GainKernel.inputIndex(inputCount: 4, outputCount: 4, outputIndex: 3) == 3)
    }

    @Test("inputIndex: inputCount less than outputCount returns outputIndex")
    func inputIndexInputLess() {
        // inputCount < outputCount: also passthrough mapping (edge case)
        #expect(GainKernel.inputIndex(inputCount: 1, outputCount: 2, outputIndex: 0) == 0)
        #expect(GainKernel.inputIndex(inputCount: 1, outputCount: 2, outputIndex: 1) == 1)
    }

    @Test("inputIndex: inputCount greater than outputCount offsets by difference")
    func inputIndexInputGreater() {
        // inputCount=3, outputCount=2: offset = 1
        // outputIndex=0 -> 1, outputIndex=1 -> 2
        #expect(GainKernel.inputIndex(inputCount: 3, outputCount: 2, outputIndex: 0) == 1)
        #expect(GainKernel.inputIndex(inputCount: 3, outputCount: 2, outputIndex: 1) == 2)
    }

    @Test("inputIndex: inputCount=4, outputCount=2 (two hardware + two tap streams)")
    func inputIndexFourTwo() {
        // offset = 2: outputIndex=0 -> 2, outputIndex=1 -> 3
        #expect(GainKernel.inputIndex(inputCount: 4, outputCount: 2, outputIndex: 0) == 2)
        #expect(GainKernel.inputIndex(inputCount: 4, outputCount: 2, outputIndex: 1) == 3)
    }

    @Test("inputIndex: several triples match formula")
    func inputIndexTriples() {
        // Each row: (inputCount, outputCount, outputIndex, expectedInputIndex)
        struct Case { var inC, outC, outI, expected: Int }
        let cases: [Case] = [
            Case(inC: 1, outC: 1, outI: 0, expected: 0),
            Case(inC: 3, outC: 1, outI: 0, expected: 2),
            Case(inC: 5, outC: 2, outI: 0, expected: 3),
            Case(inC: 5, outC: 2, outI: 1, expected: 4),
            Case(inC: 2, outC: 4, outI: 0, expected: 0),
            Case(inC: 2, outC: 4, outI: 3, expected: 3)
        ]
        for c in cases {
            #expect(
                GainKernel.inputIndex(inputCount: c.inC, outputCount: c.outC, outputIndex: c.outI) == c.expected,
                "\(c.inC)/\(c.outC)/\(c.outI)"
            )
        }
    }

    // MARK: - applyGain: basic gain

    @Test("applyGain: gain 0.5 halves all samples")
    func applyGainHalf() {
        let input: [Float] = [1.0, -1.0, 0.5, -0.5]
        var output = [Float](repeating: 0, count: 4)
        var gain: Float = 0.5
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: srcBytes.count,
                    destination: dstBytes.baseAddress!,
                    outputBytes: dstBytes.count,
                    gain: &gain,
                    shouldClip: false
                )
            }
        }
        #expect(approx(output[0], 0.5))
        #expect(approx(output[1], -0.5))
        #expect(approx(output[2], 0.25))
        #expect(approx(output[3], -0.25))
    }

    @Test("applyGain: gain 2.0 with clipping clips to +-1")
    func applyGainDoubleWithClipping() {
        let input: [Float] = [0.6, -0.6, 0.3, -0.3]
        var output = [Float](repeating: 0, count: 4)
        var gain: Float = 2.0
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: srcBytes.count,
                    destination: dstBytes.baseAddress!,
                    outputBytes: dstBytes.count,
                    gain: &gain,
                    shouldClip: true
                )
            }
        }
        // 0.6 * 2 = 1.2, clipped to 1.0
        #expect(approx(output[0], 1.0))
        // -0.6 * 2 = -1.2, clipped to -1.0
        #expect(approx(output[1], -1.0))
        // 0.3 * 2 = 0.6, within range
        #expect(approx(output[2], 0.6))
        // -0.3 * 2 = -0.6, within range
        #expect(approx(output[3], -0.6))
    }

    @Test("applyGain: gain 2.0 without clipping does not clip")
    func applyGainDoubleNoClipping() {
        let input: [Float] = [0.6, -0.6]
        var output = [Float](repeating: 0, count: 2)
        var gain: Float = 2.0
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: srcBytes.count,
                    destination: dstBytes.baseAddress!,
                    outputBytes: dstBytes.count,
                    gain: &gain,
                    shouldClip: false
                )
            }
        }
        #expect(approx(output[0], 1.2))
        #expect(approx(output[1], -1.2))
    }

    // MARK: - applyGain: size mismatch

    @Test("applyGain: smaller input processes only min(inputBytes, outputBytes) samples")
    func applyGainSmallerInput() {
        let input: [Float] = [0.5, 0.5] // 8 bytes
        var output = [Float](repeating: 99.0, count: 4) // 16 bytes
        var gain: Float = 1.0
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: srcBytes.count, // 8 bytes
                    destination: dstBytes.baseAddress!,
                    outputBytes: dstBytes.count, // 16 bytes
                    gain: &gain,
                    shouldClip: false
                )
            }
        }
        // Only first 2 samples (8 bytes) processed
        #expect(approx(output[0], 0.5))
        #expect(approx(output[1], 0.5))
        // Remaining bytes untouched (99.0) — GainKernel does not zero-fill
        #expect(approx(output[2], 99.0))
        #expect(approx(output[3], 99.0))
    }

    @Test("applyGain: smaller output limits to outputBytes samples")
    func applyGainSmallerOutput() {
        let input: [Float] = [0.3, 0.3, 0.3, 0.3] // 16 bytes
        var output = [Float](repeating: 0.0, count: 2) // 8 bytes
        var gain: Float = 1.0
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: srcBytes.count, // 16 bytes
                    destination: dstBytes.baseAddress!,
                    outputBytes: dstBytes.count, // 8 bytes
                    gain: &gain,
                    shouldClip: false
                )
            }
        }
        #expect(approx(output[0], 0.3))
        #expect(approx(output[1], 0.3))
    }

    @Test("applyGain: zero bytes is a no-op")
    func applyGainZeroBytes() {
        let input: [Float] = [1.0]
        var output = [Float](repeating: 99.0, count: 1)
        var gain: Float = 2.0
        input.withUnsafeBytes { srcBytes in
            output.withUnsafeMutableBytes { dstBytes in
                GainKernel.applyGain(
                    source: srcBytes.baseAddress!,
                    inputBytes: 0,
                    destination: dstBytes.baseAddress!,
                    outputBytes: 0,
                    gain: &gain,
                    shouldClip: false
                )
            }
        }
        // No crash and output unchanged
        #expect(approx(output[0], 99.0))
    }
}

// MARK: - Approximate equality helper

private func approx(_ a: Float, _ b: Float, tolerance: Float = 1e-5) -> Bool {
    abs(a - b) < tolerance
}
