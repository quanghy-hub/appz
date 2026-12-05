import Foundation
import Testing

@Suite("AudioPCM")
struct AudioPCMTests {
    @Test("WAV có header 44 byte và đúng kích thước PCM")
    func buildsWAVHeader() {
        let samples = [Float](repeating: 0.1, count: 100)
        let data = AudioPCM.wav(from: samples)
        #expect(data.count == 44 + 200)
        #expect(String(data: data.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: data[8 ..< 12], encoding: .ascii) == "WAVE")
    }
}
