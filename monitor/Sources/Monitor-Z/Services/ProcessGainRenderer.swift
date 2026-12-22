import Accelerate
import AudioToolbox
import CoreAudio
import Foundation
import os

protocol ProcessGainRendering: AnyObject, Sendable {
    var audioObjectIDs: [UInt32] { get }
    var gain: Float { get set }
    /// UID of the default output device this renderer was built against; nil when unknown.
    var outputDeviceUID: String? { get }
    func stop()
}

extension ProcessGainRendering {
    var outputDeviceUID: String? { nil }
}

// MARK: - A4: Pure, hardware-free kernel logic extracted for testability

/// Pure DSP helper with no allocation, logging, or locking.
/// All functions are static so they can be called from the real-time IOProc callback.
enum GainKernel {
    /// Maps an output buffer index to the corresponding input buffer index.
    /// When the aggregate device has more input streams than output streams, the tap
    /// streams are appended after the hardware sub-device input streams, so we offset
    /// by `inputCount - outputCount` to skip the sub-device buffers.
    ///
    /// - Parameters:
    ///   - inputCount:  Total number of input buffers.
    ///   - outputCount: Total number of output buffers.
    ///   - outputIndex: The output buffer index being mapped.
    /// - Returns: The corresponding input buffer index.
    static func inputIndex(inputCount: Int, outputCount: Int, outputIndex: Int) -> Int {
        inputCount > outputCount
            ? inputCount - outputCount + outputIndex
            : outputIndex
    }

    /// Applies `gain` to `samples` samples from `source` into `destination` and
    /// optionally clips the result to [-1, 1] when `shouldClip` is true.
    /// Processes only `min(inputBytes, outputBytes) / sizeof(Float)` samples.
    ///
    /// - Parameters:
    ///   - source:      Raw bytes of the input buffer.
    ///   - inputBytes:  Byte count reported by the input AudioBuffer.
    ///   - destination: Raw bytes of the output buffer.
    ///   - outputBytes: Byte count reported by the output AudioBuffer.
    ///   - gain:        Gain multiplier (mutated in-place for vDSP).
    ///   - shouldClip:  When true, clamp output samples to [-1, 1].
    static func applyGain(
        source: UnsafeRawPointer,
        inputBytes: Int,
        destination: UnsafeMutableRawPointer,
        outputBytes: Int,
        gain: inout Float,
        shouldClip: Bool
    ) {
        let bytes = min(inputBytes, outputBytes)
        guard bytes > 0 else { return }
        let samples = bytes / MemoryLayout<Float>.size
        let src = source.assumingMemoryBound(to: Float.self)
        let dst = destination.assumingMemoryBound(to: Float.self)
        vDSP_vsmul(src, 1, &gain, dst, 1, vDSP_Length(samples))
        if shouldClip {
            var low: Float = -1
            var high: Float = 1
            vDSP_vclip(dst, 1, &low, &high, dst, 1, vDSP_Length(samples))
        }
    }
}

/// This creates a CoreAudio process tap to intercept audio from target processes.
/// It uses an aggregate device combining the output device with the tap.
/// The IOProc callback scales audio samples using vDSP for real-time performance.
///
/// `@unchecked Sendable` justification: the mutable state is either (a) the gain value, owned by
/// `GainState` and serialised by its `OSAllocatedUnfairLock`, or (b) the teardown handles (`tapID`,
/// `aggregateID`, `ioProc`), which are written only by the single caller that wins
/// `StopGuard.markStopped()` — that lock is the happens-before edge for every reader, including `deinit`.
/// `audioObjectIDs` and `maxGain` are immutable. Not `Sendable`-checked because the `init?` stores the
/// teardown handles as mutable `var`s. Concurrently covered by `ProcessGainRendererConcurrencyTests`
/// (100+ parallel gain reads/writes and `stop()` calls).
@available(macOS 14.4, *)
final class ProcessGainRenderer: ProcessGainRendering, @unchecked Sendable {
    let audioObjectIDs: [UInt32]
    /// Default output device UID captured at build time; the engine rebuilds the renderer
    /// when the current default output UID no longer matches (AirPods to speakers etc.).
    private(set) var outputDeviceUID: String?

    var gain: Float {
        get { gainState.value }
        set { gainState.value = min(max(newValue, 0), maxGain) }
    }

    /// Holds the gain value shared by the IOProc callback (real-time thread) and the main thread.
    /// `Sendable` is *checked*: the value lives inside an `OSAllocatedUnfairLock`, which is the same
    /// `os_unfair_lock` primitive used previously but is `Sendable` for `Sendable` state.
    /// Internal (not `private`) so the concurrency stress test can drive it directly.
    final class GainState: Sendable {
        private let storage: OSAllocatedUnfairLock<Float>

        init(value: Float) {
            storage = OSAllocatedUnfairLock(initialState: value)
        }

        var value: Float {
            get { storage.withLock { $0 } }
            set { storage.withLock { $0 = newValue } }
        }
    }

    private let gainState: GainState
    private let maxGain: Float
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?

    /// A2: atomic "stopped" flag so `stop()` is idempotent from any thread.
    /// `Sendable` is *checked*: the flag lives inside an `OSAllocatedUnfairLock`, so the
    /// check-and-mark is a single critical section and a second call is always a no-op.
    /// Internal (not `private`) so the concurrency stress test can drive it directly.
    final class StopGuard: Sendable {
        private let stopped = OSAllocatedUnfairLock(initialState: false)

        /// Marks the guard as stopped.
        /// - Returns: `true` on the first call (caller must do teardown), `false` on every subsequent call.
        func markStopped() -> Bool {
            stopped.withLock { state -> Bool in
                guard !state else { return false }
                state = true
                return true
            }
        }
    }

    private let stopGuard = StopGuard()

    /// Initializes the process gain renderer.
    /// - Parameters:
    ///   - audioObjectIDs: The target processes to intercept.
    ///   - gain: The initial gain multiplier.
    ///   - maxGain: The maximum allowed gain multiplier.
    /// - Returns: Nil if there is a failure in creating the tap, aggregate device, or starting rendering.
    init?(audioObjectIDs: [UInt32], gain: Float, maxGain: Float) {
        self.audioObjectIDs = audioObjectIDs.sorted()
        self.maxGain = maxGain
        gainState = GainState(value: min(max(gain, 0), maxGain))

        guard let outputUID = Self.defaultOutputDeviceUID() else {
            logger.warning("Process volume renderer failed: missing default output device")
            return nil
        }
        outputDeviceUID = outputUID

        let tapDescription = CATapDescription(stereoMixdownOfProcesses: self.audioObjectIDs)
        tapDescription.muteBehavior = .mutedWhenTapped
        tapDescription.isPrivate = true

        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &tapID)
        guard tapStatus == noErr, tapID != 0 else {
            logger.warning("Process volume renderer failed: create tap status \(tapStatus)")
            return nil
        }

        guard createAggregateDevice(outputUID: outputUID, tapUID: tapDescription.uuid.uuidString) else {
            logger.warning("Process volume renderer failed: create aggregate device")
            AudioHardwareDestroyProcessTap(tapID)
            return nil
        }

        guard startRendering() else {
            logger.warning("Process volume renderer failed: start rendering")
            stop()
            return nil
        }
    }

    /// Stops the renderer and performs cleanup. Idempotent and thread-safe.
    /// A second (or concurrent) call is a guaranteed no-op.
    /// Cleanup order: stops and destroys IOProc, then aggregate device, then tap device.
    func stop() {
        guard stopGuard.markStopped() else { return }

        if let ioProc {
            AudioDeviceStop(aggregateID, ioProc)
            AudioDeviceDestroyIOProcID(aggregateID, ioProc)
            self.ioProc = nil
        }

        if aggregateID != 0 {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = 0
        }

        if tapID != 0 {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = 0
        }
    }

    deinit {
        stop()
    }

    private func createAggregateDevice(outputUID: String, tapUID: String) -> Bool {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Monitor-Z Mixer",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: true
            ]],
            kAudioAggregateDeviceTapAutoStartKey: true
        ]

        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &aggregateID)
        guard status == noErr, aggregateID != 0 else {
            logger.warning("Process volume renderer failed: aggregate status \(status)")
            return false
        }
        return true
    }

    /// Starts the IOProc callback flow.
    /// The callback intercepts input buffers from the tap, scales audio samples using vDSP,
    /// and writes the result to output buffers for real-time performance.
    /// Whether an aggregate stream format is the interleave float PCM the gain kernel expects.
    /// Anything else would be garbled by interpreting the samples as Float, so callers fall back
    /// to no renderer (passthrough) instead of building one.
    static func isExpectedStreamFormat(_ format: AudioStreamBasicDescription) -> Bool {
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mSampleRate > 0,
              (1 ... 8).contains(Int(format.mChannelsPerFrame)),
              format.mBitsPerChannel == 32,
              (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0,
              (format.mFormatFlags & kAudioFormatFlagIsPacked) != 0
        else { return false }
        return true
    }

    private func startRendering() -> Bool {
        // Validate the aggregate stream format before interpreting samples as Float in the IOProc.
        // Only a successfully read but unexpected format aborts the build (renderer nil = passthrough);
        // a failed read keeps the previous behaviour rather than disabling the feature outright.
        var streamFormat = AudioStreamBasicDescription()
        var formatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let formatStatus = withUnsafeMutablePointer(to: &streamFormat) { pointer in
            AudioObjectGetPropertyData(aggregateID, &formatAddress, 0, nil, &formatSize, pointer)
        }
        if formatStatus == noErr, formatSize == UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
           !Self.isExpectedStreamFormat(streamFormat)
        {
            logger.warning("Process volume renderer failed: unexpected stream format")
            return false
        }
        let state = gainState
        let created = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil) { _, input, _, output, _ in
            let inputBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputBuffers = UnsafeMutableAudioBufferListPointer(output)
            var gain = state.value
            let shouldClip = gain > 1

            let inputCount = inputBuffers.count
            let outputCount = outputBuffers.count
            for outputIndex in 0 ..< outputCount {
                let inputIndex = GainKernel.inputIndex(
                    inputCount: inputCount,
                    outputCount: outputCount,
                    outputIndex: outputIndex
                )
                guard inputIndex < inputCount else {
                    if let outputData = outputBuffers[outputIndex].mData {
                        memset(outputData, 0, Int(outputBuffers[outputIndex].mDataByteSize))
                    }
                    continue
                }

                let outputBuffer = outputBuffers[outputIndex]
                guard let inputData = inputBuffers[inputIndex].mData,
                      let destination = outputBuffer.mData
                else {
                    if let outputData = outputBuffer.mData {
                        memset(outputData, 0, Int(outputBuffer.mDataByteSize))
                    }
                    continue
                }

                GainKernel.applyGain(
                    source: inputData,
                    inputBytes: Int(inputBuffers[inputIndex].mDataByteSize),
                    destination: destination,
                    outputBytes: Int(outputBuffer.mDataByteSize),
                    gain: &gain,
                    shouldClip: shouldClip
                )
            }
        }

        guard created == noErr, let ioProc else {
            logger.warning("Process volume renderer failed: IOProc status \(created)")
            return false
        }

        let startStatus = AudioDeviceStart(aggregateID, ioProc)
        guard startStatus == noErr else {
            logger.warning("Process volume renderer failed: start status \(startStatus)")
            return false
        }
        return true
    }

    /// Current default output device UID, for the engine's stale-device rebuild check.
    static func currentDefaultOutputDeviceUID() -> String? {
        defaultOutputDeviceUID()
    }

    private static func defaultOutputDeviceUID() -> String? {
        var outputDevice = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &outputDevice),
              outputDevice != 0 else { return nil }

        var uid: CFString = "" as CFString
        guard read(outputDevice, kAudioDevicePropertyDeviceUID, &uid) else { return nil }
        return uid as String
    }

    private static func read(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             _ value: inout some Any) -> Bool
    {
        AudioObjectProperty.read(objectID, selector, &value)
    }
}
