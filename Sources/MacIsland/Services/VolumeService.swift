import Foundation
import Combine
import CoreAudio
import AudioToolbox

/// Volumen del dispositivo de salida mediante CoreAudio (API pública), sin sondeo.
@MainActor
final class VolumeService: ObservableObject {
    @Published private(set) var level: Double = 0
    @Published private(set) var muted = false
    var onChange: () -> Void = {}

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var running = false
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var valueListener: AudioObjectPropertyListenerBlock?

    var symbolName: String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private static func defaultDeviceAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func muteAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func start() {
        guard !running else { return }
        running = true
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.attachToDefaultDevice() }
        }
        var address = Self.defaultDeviceAddress()
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener)
        deviceListener = listener
        attachToDefaultDevice()
    }

    func stop() {
        guard running else { return }
        running = false
        detach()
        if let listener = deviceListener {
            var address = Self.defaultDeviceAddress()
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener)
        }
        deviceListener = nil
    }

    private func attachToDefaultDevice() {
        guard running else { return }
        detach()
        var address = Self.defaultDeviceAddress()
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != AudioObjectID(kAudioObjectUnknown) else { return }
        device = id
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.read(notify: true) }
        }
        var volume = Self.volumeAddress()
        var mute = Self.muteAddress()
        AudioObjectAddPropertyListenerBlock(id, &volume, DispatchQueue.main, listener)
        AudioObjectAddPropertyListenerBlock(id, &mute, DispatchQueue.main, listener)
        valueListener = listener
        read(notify: false)
    }

    private func detach() {
        if let listener = valueListener {
            var volume = Self.volumeAddress()
            var mute = Self.muteAddress()
            AudioObjectRemovePropertyListenerBlock(device, &volume, DispatchQueue.main, listener)
            AudioObjectRemovePropertyListenerBlock(device, &mute, DispatchQueue.main, listener)
        }
        valueListener = nil
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func read(notify: Bool) {
        var address = Self.volumeAddress()
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        // Algunas salidas (HDMI, ciertas interfaces) no exponen volumen.
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return }
        var muteAddress = Self.muteAddress()
        var muteValue = UInt32(0)
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        let isMuted = AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &muteSize, &muteValue) == noErr && muteValue != 0
        let newLevel = Double(value)
        guard abs(newLevel - level) > 0.001 || isMuted != muted else { return }
        level = newLevel
        muted = isMuted
        if notify { onChange() }
    }

    func setLevel(_ value: Double) {
        guard running, device != AudioObjectID(kAudioObjectUnknown) else { return }
        var address = Self.volumeAddress()
        var v = Float32(min(1, max(0, value)))
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        if muted && v > 0 {
            var muteAddress = Self.muteAddress()
            var off = UInt32(0)
            AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        }
    }
}
