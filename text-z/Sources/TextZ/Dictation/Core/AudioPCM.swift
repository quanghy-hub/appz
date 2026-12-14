import Foundation

public enum AudioPCM {
    public static let sampleRate = 16000

    /// Float [-1, 1] → Int16 little-endian (định dạng Gemini Live và WAV đều dùng).
    public static func int16Data(from samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let clamped = max(-1, min(1, sample))
            var value = Int16(clamped * 32767)
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func wav(from samples: [Float], sampleRate: Int = sampleRate) -> Data {
        let pcm = int16Data(from: samples)
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(pcm.count)

        var header = Data()
        header.append(contentsOf: Array("RIFF".utf8))
        header.append(littleEndian: 36 + dataSize)
        header.append(contentsOf: Array("WAVEfmt ".utf8))
        header.append(littleEndian: UInt32(16)) // PCM chunk size
        header.append(littleEndian: UInt16(1)) // PCM
        header.append(littleEndian: UInt16(1)) // mono
        header.append(littleEndian: UInt32(sampleRate))
        header.append(littleEndian: byteRate)
        header.append(littleEndian: UInt16(2)) // block align
        header.append(littleEndian: UInt16(16)) // bits
        header.append(contentsOf: Array("data".utf8))
        header.append(littleEndian: dataSize)
        header.append(pcm)
        return header
    }

    /// Ngưỡng RMS của cửa sổ ngắn để coi là có tiếng nói: dùng chung cho session và Groq.
    public static let minSpeechWindowRMS: Float = 0.0015

    /// RMS lớn nhất tính theo cửa sổ 100ms không chồng nhau: tiếng nói nhỏ nằm trong đoạn
    /// thu dài phần lớn im lặng không bị RMS toàn đoạn làm loãng tới mức bị coi là im lặng.
    public static func maxWindowRMS(_ samples: [Float], windowMilliseconds: Int = 100) -> Float {
        let window = max(1, sampleRate * windowMilliseconds / 1000)
        var peak: Float = 0
        var index = 0
        while index < samples.count {
            let end = min(index + window, samples.count)
            var sum: Float = 0
            for sample in samples[index ..< end] {
                sum += sample * sample
            }
            let value = (sum / Float(end - index)).squareRoot()
            if value > peak {
                peak = value
            }
            index = end
        }
        return peak
    }

    /// Có cửa sổ 100ms nào vượt ngưỡng tiếng nói hay không.
    public static func hasSpeech(_ samples: [Float]) -> Bool {
        maxWindowRMS(samples) > minSpeechWindowRMS
    }

    /// RMS thô để bỏ đoạn im lặng/tiếng tách rất ngắn.
    public static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        return (sum / Float(samples.count)).squareRoot()
    }
}

private extension Data {
    mutating func append(littleEndian value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    mutating func append(littleEndian value: UInt16) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
