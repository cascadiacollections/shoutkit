@testable import PlayerFeatureCore
import Testing

struct NowPlayingShaderGateTests {
    @Test func `playing with the visualizer on runs the shader`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: false,
                lowPowerMode: false,
                sceneIsActive: true,
                isPlaying: true,
                visualizerEnabled: true,
            ),
        )
    }

    @Test func `reduce motion turns the shader off`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: true,
                lowPowerMode: false,
                sceneIsActive: true,
                isPlaying: true,
                visualizerEnabled: true,
            ) == false,
        )
    }

    @Test func `low power mode turns the shader off`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: false,
                lowPowerMode: true,
                sceneIsActive: true,
                isPlaying: true,
                visualizerEnabled: true,
            ) == false,
        )
    }

    @Test func `an inactive scene turns the shader off`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: false,
                lowPowerMode: false,
                sceneIsActive: false,
                isPlaying: true,
                visualizerEnabled: true,
            ) == false,
        )
    }

    @Test func `paused playback turns the shader off`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: false,
                lowPowerMode: false,
                sceneIsActive: true,
                isPlaying: false,
                visualizerEnabled: true,
            ) == false,
        )
    }

    @Test func `the visualizer setting off turns the shader off`() {
        #expect(
            NowPlayingShaderGate.shouldRun(
                reduceMotion: false,
                lowPowerMode: false,
                sceneIsActive: true,
                isPlaying: true,
                visualizerEnabled: false,
            ) == false,
        )
    }
}

struct NowPlayingShaderDriveTests {
    @Test func `silent bands report zero energy`() {
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [0, 0, 0]) == 0)
    }

    @Test func `mean energy averages the bands and clamps to one`() {
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [0.2, 0.4, 0.6]) == 0.4)
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [2, 2]) == 1)
    }

    @Test func `empty bands report zero energy`() {
        #expect(NowPlayingShaderDrive.meanEnergy(bands: []) == 0)
    }

    @Test func `intensity and speed rise with energy and stay subtle`() {
        #expect(NowPlayingShaderDrive.intensity(energy: 0) == 0.16)
        #expect(NowPlayingShaderDrive.speed(energy: 0) == 0.4)
        #expect(NowPlayingShaderDrive.intensity(energy: 1) == 0.42)
        #expect(NowPlayingShaderDrive.speed(energy: 1) == 1.3)
        #expect(NowPlayingShaderDrive.intensity(energy: 4) == 0.42)
        #expect(NowPlayingShaderDrive.speed(energy: 4) == 1.4)
    }

    @Test func `non-finite and negative bands do not poison mean energy`() {
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [.nan, 0.6]) == 0.3)
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [.infinity, 0]) == 0)
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [-0.6, 0.6]) == 0.3)
        #expect(NowPlayingShaderDrive.meanEnergy(bands: [.nan, .infinity, -.infinity]) == 0)
    }

    @Test func `non-finite energy keeps intensity and speed at idle`() {
        for energy in [Float.nan, .infinity, -.infinity] {
            #expect(NowPlayingShaderDrive.intensity(energy: energy) == 0.16)
            #expect(NowPlayingShaderDrive.speed(energy: energy) == 0.4)
        }
    }
}
