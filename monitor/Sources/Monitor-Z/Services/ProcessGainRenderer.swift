import Accelerate
import AudioToolbox
import CoreAudio
import Foundation
import os

protocol ProcessGainRendering: AnyObject, Sendable {
    var audioObjectIDs: [UInt32] { get }
    var gain: Float { get set }
    func stop()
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
/// GainState uses os_unfair_lock for thread-safe cross-thread access.
@available(macOS 14.4, *)
final class ProcessGainRenderer: ProcessGainRendering, @unchecked Sendable {
    let audioObjectIDs: [UInt32]

    var gain: Float {
        get { gainState.value }
        set { gainState.value = min(max(newValue, 0), maxGain) }
    }

    /// GainState uses @unchecked Sendable + lock pattern to safely allow cross-thread access
    /// to the gain value from the IOProc callback and main thread.
    private final class GainState: @unchecked Sendable {
        private var _value: Float
        private var lock = os_unfair_lock()

        init(value: Float) {
            _value = value
        }

        var value: Float {
            get {
                os_unfair_lock_lock(&lock)
                defer { os_unfair_lock_unlock(&lock) }
                return _value
            }
            set {
                os_unfair_lock_lock(&lock)
                _value = newValue
                os_unfair_lock_unlock(&lock)
            }
        }
    }

    private let gainState: GainState
    private let maxGain: Float
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?

    // A2: atomic "stopped" flag so stop() is idempotent from any thread.
    // Uses os_unfair_lock (same pattern as GainState) so the check-and-mark
    // is a single critical section and a second call is always a no-op.
    private final class StopGuard: @unchecked Sendable {
        private var _stopped = false
        private var lock = os_unfair_lock()

        /// Marks the guard as stopped.
        /// - Returns: `true` on the first call (caller must do teardown), `false` on every subsequent call.
        func markStopped() -> Bool {
            os_unfair_lock_lock(&lock)
            defer { os_unfair_lock_unlock(&lock) }
            guard !_stopped else { return false }
            _stopped = true
            return true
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
            kAudioAggregateDeviceNameKey: "NetSpeedMonitor Mixer",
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
    private func startRendering() -> Bool {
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

    private static func defaultOutputDeviceUID() -> String? {
        var outputDevice = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &outputDevice),
              outputDevice != 0 else { return nil }

        var uid: CFString = "" as CFString
        guard read(outputDevice, kAudioDevicePropertyDeviceUID, &uid) else { return nil }
        return uid as String
    }

    private static func read<T>(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ value: inout T) -> Bool
    {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer) == noErr
        }
    }
}
