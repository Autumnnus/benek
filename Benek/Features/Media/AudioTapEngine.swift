import CoreAudio
import Foundation
import OSLog

nonisolated enum AudioTapError: Error, CustomStringConvertible {
    case tap(OSStatus)
    case aggregate(OSStatus)
    case ioProc(OSStatus)
    case start(OSStatus)

    var description: String {
        switch self {
        case .tap(let status): "tap creation failed (\(status))"
        case .aggregate(let status): "aggregate device creation failed (\(status))"
        case .ioProc(let status): "IOProc creation failed (\(status))"
        case .start(let status): "device start failed (\(status))"
        }
    }
}

/// System-wide stereo tap (excluding our own process) + an aggregate device private to this process + IOProc.
/// All Core Audio calls run on its own serial queue; the main thread is never blocked.
nonisolated final class AudioTapEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "\(AppIdentity.bundleID).audio-tap", qos: .userInitiated)
    // The following are accessed only on `queue`.
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var formatListener: AudioObjectPropertyListenerBlock?
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "spectrum")

    private static var formatAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Tears down the old session if any and sets up a new one. `onFormatChange` is called when the tap's format (e.g. sample rate) changes.
    func open(bandCount: Int,
              onFormatChange: @escaping @Sendable () -> Void,
              completion: @escaping @Sendable (Result<AudioTapAnalyzer, AudioTapError>) -> Void) {
        queue.async { [self] in
            teardown()
            do throws(AudioTapError) {
                completion(.success(try build(bandCount: bandCount, onFormatChange: onFormatChange)))
            } catch {
                teardown()
                completion(.failure(error))
            }
        }
    }

    func close() {
        queue.async { [self] in teardown() }
    }

    private func build(bandCount: Int,
                       onFormatChange: @escaping @Sendable () -> Void) throws(AudioTapError) -> AudioTapAnalyzer {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: Self.ownProcessObject().map { [$0] } ?? [])
        description.name = "Benek Spektrum"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted

        // On the first call the "System Audio Recording" permission is requested here.
        var tap = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != kAudioObjectUnknown else { throw .tap(status) }
        tapID = tap

        var address = Self.formatAddress
        let listener: AudioObjectPropertyListenerBlock = { _, _ in onFormatChange() }
        if AudioObjectAddPropertyListenerBlock(tap, &address, queue, listener) == noErr {
            formatListener = listener
        }

        let composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Benek Spektrum",
            kAudioAggregateDeviceUIDKey: "\(AppIdentity.bundleID).spectrum.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceTapAutoStartKey: 0,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString,
                 kAudioSubTapDriftCompensationKey: 0],
            ],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate)
        guard status == noErr, aggregate != kAudioObjectUnknown else { throw .aggregate(status) }
        aggregateID = aggregate

        // Larger buffer: fewer wakeups, less CPU (the analysis runs at ~60 Hz anyway).
        var frames: UInt32 = 1024
        var sizeAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(aggregate, &sizeAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(aggregate, &sizeAddress, 0, nil, &size, &frames)
        logger.info("aggregate device \(aggregate) ready, buffer \(frames) frames")

        let analyzer = AudioTapAnalyzer(bandCount: bandCount,
                                        sampleRate: Self.sampleRate(tap: tap, aggregate: aggregate))
        var proc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil, analyzer.makeIOBlock())
        guard status == noErr, let proc else { throw .ioProc(status) }
        procID = proc

        status = AudioDeviceStart(aggregate, proc)
        guard status == noErr else { throw .start(status) }
        return analyzer
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)

        if tapID != kAudioObjectUnknown {
            if let formatListener {
                var address = Self.formatAddress
                AudioObjectRemovePropertyListenerBlock(tapID, &address, queue, formatListener)
            }
            AudioHardwareDestroyProcessTap(tapID)
        }
        formatListener = nil
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private static func ownProcessObject() -> AudioObjectID? {
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    private static func sampleRate(tap: AudioObjectID, aggregate: AudioObjectID) -> Double {
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = formatAddress
        if AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            return format.mSampleRate
        }
        var rate: Float64 = 0
        size = UInt32(MemoryLayout<Float64>.size)
        address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(aggregate, &address, 0, nil, &size, &rate)
        return rate > 0 ? rate : 48_000
    }
}
