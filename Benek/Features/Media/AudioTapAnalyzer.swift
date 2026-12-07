import Accelerate
import CoreAudio
import Synchronization

/// Windowed FFT and logarithmic band analysis running on the audio thread.
/// No memory allocation, locks or main-actor access on the real-time path: all buffers are allocated up front,
/// and results are handed to the main thread through a lock-free triple buffer (`readLatest`).
nonisolated final class AudioTapAnalyzer: @unchecked Sendable {
    let bandCount: Int
    let sampleRate: Double

    private let fftSize: Int
    private let half: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private let hop: Int
    private let monoCapacity = 8192
    /// So that a full-scale sine ≈ 0 dB (to account for the 2× zrip gain and the 0.5 Hann gain).
    private let powerScale: Float

    private let window: UnsafeMutablePointer<Float>
    private let ring: UnsafeMutablePointer<Float>
    private let mono: UnsafeMutablePointer<Float>
    private let frame: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let power: UnsafeMutablePointer<Float>
    private let bandLow: UnsafeMutablePointer<Int>
    private let bandHigh: UnsafeMutablePointer<Int>
    private let bandDB: UnsafeMutablePointer<Float>
    private let ceiling: UnsafeMutablePointer<Float>
    private let smoothed: UnsafeMutablePointer<Float>
    /// Triple buffer: writer, middle and reader slots (3 × bandCount).
    private let slots: UnsafeMutablePointer<Float>
    private let state: UnsafeMutablePointer<State>
    private let readerSlot: UnsafeMutablePointer<Int>
    /// Index of the middle slot | new-data flag.
    private let middle = Atomic<Int>(1)
    private let callbacks = Atomic<UInt64>(0)

    /// Start of the AudioBuffer array inside the AudioBufferList.
    private let buffersOffset = MemoryLayout<AudioBufferList>.offset(of: \AudioBufferList.mBuffers)!

    // Constants are computed properties: avoids lazy initialization (swift_once) on the audio thread.
    private static var dirtyBit: Int { 4 }
    private static var slotMask: Int { 3 }

    // Settings
    private static var minFrequency: Double { 60 }
    private static var maxFrequency: Double { 12_000 }
    private static var analysisRate: Double { 60 }
    private static var floorDB: Float { -72 }
    private static var rangeDB: Float { 20 }
    /// Anything this far below the ceiling already counts as full (so peaks reach 1).
    private static var headroomDB: Float { 1.5 }
    /// The band ceiling may drop at most this far below the highest band's ceiling (keeps the balance between bands).
    private static var couplingDB: Float { 18 }
    private static var ceilingFallPerSecond: Float { 4 }
    private static var curve: Float { 1.6 }
    private static var attackTime: Float { 0.035 }
    private static var releaseTime: Float { 0.22 }
    private static var silencePeak: Float { 1e-5 }

    nonisolated private struct State {
        var writeIndex = 0
        var sinceAnalysis = 0
        var silentRun = 0
        var writerSlot = 0
    }

    init(bandCount: Int, sampleRate: Double) {
        let rate = sampleRate > 8000 ? sampleRate : 48_000
        self.bandCount = max(bandCount, 1)
        self.sampleRate = rate
        // ~40 ms window: 2048 samples at 44.1/48 kHz, 4096 at 96 kHz.
        var log2n = 9
        while (1 << log2n) < Int(rate * 0.04) && log2n < 14 { log2n += 1 }
        self.log2n = vDSP_Length(log2n)
        fftSize = 1 << log2n
        half = fftSize / 2
        fftSetup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2))!
        hop = max(Int(rate / Self.analysisRate), 64)
        powerScale = 4 / Float(fftSize * fftSize)

        window = .allocate(capacity: fftSize)
        vDSP_hann_window(window, vDSP_Length(fftSize), Int32(vDSP_HANN_DENORM))
        ring = .allocate(capacity: fftSize)
        ring.initialize(repeating: 0, count: fftSize)
        mono = .allocate(capacity: monoCapacity)
        mono.initialize(repeating: 0, count: monoCapacity)
        frame = .allocate(capacity: fftSize)
        frame.initialize(repeating: 0, count: fftSize)
        real = .allocate(capacity: half)
        real.initialize(repeating: 0, count: half)
        imag = .allocate(capacity: half)
        imag.initialize(repeating: 0, count: half)
        power = .allocate(capacity: half)
        power.initialize(repeating: 0, count: half)

        let count = self.bandCount
        bandLow = .allocate(capacity: count)
        bandHigh = .allocate(capacity: count)
        bandDB = .allocate(capacity: count)
        bandDB.initialize(repeating: Self.floorDB, count: count)
        ceiling = .allocate(capacity: count)
        ceiling.initialize(repeating: Self.floorDB + Self.rangeDB, count: count)
        smoothed = .allocate(capacity: count)
        smoothed.initialize(repeating: 0, count: count)
        slots = .allocate(capacity: count * 3)
        slots.initialize(repeating: 0, count: count * 3)
        state = .allocate(capacity: 1)
        state.initialize(to: State())
        readerSlot = .allocate(capacity: 1)
        readerSlot.initialize(to: 2)

        // Logarithmically spaced band edges (in FFT bins).
        let binWidth = rate / Double(fftSize)
        let top = min(Self.maxFrequency, rate * 0.45)
        let ratio = pow(top / Self.minFrequency, 1 / Double(count))
        for band in 0..<count {
            let low = Self.minFrequency * pow(ratio, Double(band))
            let high = Self.minFrequency * pow(ratio, Double(band + 1))
            let lowBin = min(max(Int((low / binWidth).rounded()), 1), half - 1)
            let highBin = min(max(Int((high / binWidth).rounded()), lowBin + 1), half)
            bandLow[band] = lowBin
            bandHigh[band] = highBin
        }
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
        window.deallocate()
        ring.deallocate()
        mono.deallocate()
        frame.deallocate()
        real.deallocate()
        imag.deallocate()
        power.deallocate()
        bandLow.deallocate()
        bandHigh.deallocate()
        bandDB.deallocate()
        ceiling.deallocate()
        smoothed.deallocate()
        slots.deallocate()
        state.deallocate()
        readerSlot.deallocate()
    }

    /// IOProc block; called on the HAL's real-time thread.
    func makeIOBlock() -> AudioDeviceIOBlock {
        { [self] _, input, _, _, _ in process(input) }
    }

    /// How many times the IOProc has been called (for stall detection).
    var callbackCount: UInt64 { callbacks.load(ordering: .relaxed) }

    /// Must be called by a single reader only (the main thread). Returns false if there is no new data.
    func readLatest(into output: inout [Float]) -> Bool {
        guard middle.load(ordering: .relaxed) & Self.dirtyBit != 0 else { return false }
        let previous = middle.exchange(readerSlot.pointee, ordering: .acquiringAndReleasing)
        readerSlot.pointee = previous & Self.slotMask
        if output.count != bandCount { output = Array(repeating: 0, count: bandCount) }
        let source = slots + readerSlot.pointee * bandCount
        output.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: source, count: bandCount) }
        return true
    }

    // MARK: - Real-time path

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        callbacks.wrappingAdd(1, ordering: .relaxed)
        let frames = mixdown(input)
        guard frames > 0 else { return }

        var peak: Float = 0
        vDSP_maxmgv(mono, 1, &peak, vDSP_Length(frames))
        appendToRing(frames)

        let s = state
        s.pointee.silentRun = peak < Self.silencePeak ? min(s.pointee.silentRun + frames, fftSize * 4) : 0
        s.pointee.sinceAnalysis += frames
        guard s.pointee.sinceAnalysis >= hop else { return }
        let dt = Float(s.pointee.sinceAnalysis) / Float(sampleRate)
        s.pointee.sinceAnalysis = 0

        analyze(dt: dt, silent: s.pointee.silentRun >= fftSize)
        publish()
    }

    /// Downmixes all channels into one (`mono`), returns the frame count.
    private func mixdown(_ list: UnsafePointer<AudioBufferList>) -> Int {
        let buffers = UnsafeRawPointer(list).advanced(by: buffersOffset).assumingMemoryBound(to: AudioBuffer.self)
        var frames = 0
        var channels = 0
        for index in 0..<Int(list.pointee.mNumberBuffers) {
            let buffer = buffers[index]
            let channelCount = Int(buffer.mNumberChannels)
            guard channelCount > 0, let data = buffer.mData else { continue }
            let available = Int(buffer.mDataByteSize) / (channelCount * MemoryLayout<Float>.size)
            guard available > 0 else { continue }
            if frames == 0 {
                frames = min(available, monoCapacity)
                vDSP_vclr(mono, 1, vDSP_Length(frames))
            }
            let count = vDSP_Length(min(available, frames))
            let samples = data.assumingMemoryBound(to: Float.self)
            for channel in 0..<channelCount {
                vDSP_vadd(samples + channel, vDSP_Stride(channelCount), mono, 1, mono, 1, count)
            }
            channels += channelCount
        }
        if channels > 1 {
            var scale = 1 / Float(channels)
            vDSP_vsmul(mono, 1, &scale, mono, 1, vDSP_Length(frames))
        }
        return frames
    }

    private func appendToRing(_ frames: Int) {
        var source = mono
        var remaining = frames
        if remaining > fftSize {
            source += remaining - fftSize
            remaining = fftSize
        }
        var index = state.pointee.writeIndex
        while remaining > 0 {
            let chunk = min(remaining, fftSize - index)
            (ring + index).update(from: source, count: chunk)
            index += chunk
            if index == fftSize { index = 0 }
            source += chunk
            remaining -= chunk
        }
        state.pointee.writeIndex = index
    }

    private func analyze(dt: Float, silent: Bool) {
        let fall = Self.ceilingFallPerSecond * dt
        let minimumCeiling = Self.floorDB + Self.rangeDB

        if silent {
            for band in 0..<bandCount {
                bandDB[band] = -160
                ceiling[band] = max(ceiling[band] - fall, minimumCeiling)
            }
        } else {
            // The ring is unrolled from oldest to newest while being multiplied by the window.
            let oldest = state.pointee.writeIndex
            let tail = fftSize - oldest
            vDSP_vmul(ring + oldest, 1, window, 1, frame, 1, vDSP_Length(tail))
            if oldest > 0 {
                vDSP_vmul(ring, 1, window + tail, 1, frame + tail, 1, vDSP_Length(oldest))
            }
            var split = DSPSplitComplex(realp: real, imagp: imag)
            frame.withMemoryRebound(to: DSPComplex.self, capacity: half) { packed in
                vDSP_ctoz(packed, 2, &split, 1, vDSP_Length(half))
            }
            vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
            vDSP_zvmags(&split, 1, power, 1, vDSP_Length(half))
            power[0] = 0 // DC + Nyquist packed together

            for band in 0..<bandCount {
                var sum: Float = 0
                let low = bandLow[band]
                vDSP_sve(power + low, 1, &sum, vDSP_Length(bandHigh[band] - low))
                let level = 10 * log10f(sum * powerScale + 1e-16)
                bandDB[band] = level
                // Automatic gain: the ceiling rises instantly and falls slowly.
                ceiling[band] = level > ceiling[band] ? level : max(ceiling[band] - fall, minimumCeiling)
            }
        }

        var loudest = minimumCeiling
        for band in 0..<bandCount { loudest = max(loudest, ceiling[band]) }

        let attack = 1 - expf(-dt / Self.attackTime)
        let release = 1 - expf(-dt / Self.releaseTime)
        for band in 0..<bandCount {
            let top = max(ceiling[band], loudest - Self.couplingDB) - Self.headroomDB
            var target = (bandDB[band] - (top - Self.rangeDB)) / Self.rangeDB
            target = bandDB[band] < Self.floorDB ? 0 : min(max(target, 0), 1)
            target = powf(target, Self.curve)
            let current = smoothed[band]
            smoothed[band] = current + (target - current) * (target > current ? attack : release)
            if smoothed[band] < 1e-4 { smoothed[band] = 0 }
        }
    }

    private func publish() {
        let slot = state.pointee.writerSlot
        (slots + slot * bandCount).update(from: smoothed, count: bandCount)
        let previous = middle.exchange(slot | Self.dirtyBit, ordering: .acquiringAndReleasing)
        state.pointee.writerSlot = previous & Self.slotMask
    }
}
