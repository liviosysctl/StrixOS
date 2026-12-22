// The room the figures hang and stand in (ApCore3D, ApClaw3D, ApBot3D): nothing behind them, and
// a pale room all around, so that their rods and their metal have something to mirror.
//
// The room is a picture (ApRoom.hdr) and not a ProceduralSkyTextureData, which it was taken from:
// that one works out half a million pixels in the thread of the shell when it is made and once
// more for every colour it is given, which held everything for half a second. It was: sky #dfe4ee
// over #f4f5f7, ground #565b66 under #b9bdc6, sunEnergy 0. As a file it is also read only once
// for all the figures of a window.
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

ExtendedSceneEnvironment {
    backgroundMode: SceneEnvironment.Transparent
    antialiasingMode: SceneEnvironment.MSAA
    antialiasingQuality: SceneEnvironment.High
    tonemapMode: SceneEnvironment.TonemapModeLinear
    lightProbe: Texture { source: "ApRoom.hdr" }
    probeExposure: 0.55
}
