// A portal of the building: an oval opening in a wall or a floor, as the portal gun of Aperture
// makes them. It is not a ring painted on the surface: it opens, growing from the point the shot
// hit, its rim of light first; inside it one looks into the dark of the other side; and it
// closes the same way back, its rim last. Both of a pair have the same shape and only their
// colour differs: the two eye colours of the slide (ApStyle.eye("atlas"), ApStyle.eye("pbody")).
//
// It lies in its own plane: x across, y along its long side, and it looks out along +z (the
// way out of the wall or up from the floor). What passes through it is cut at that plane by the
// surface it lies on: the wall or the floor hides the part that is through, so whatever lies on
// one stands on a surface that is solid behind it (the rooms' walls and floors are).
// Looking through it at the other side would mean drawing the whole building once more for
// every portal and frame; the dark with the rim costs one flat picture and nothing while it
// stands still.
//   ApPortal3D { orange: true; size: 120; open: true }
import QtQuick
import QtQuick3D

Node {
    id: portal

    /// Orange, or blue
    property bool orange: false
    /// Its height in units of the scene; it is as wide as the game's portals are for their height
    property real size: 120
    readonly property real wide: size * 64 / 112
    /// Open, or closed (it grows open and shrinks shut when this changes)
    property bool open: false
    /// How far it is open, from 0 to 1, and how far its rim swells as it opens
    property real shown: 0
    property real flare: 0
    readonly property color colour: orange ? ApStyle.eye("pbody") : ApStyle.eye("atlas")
    /// It has opened, or is closed again: for a sound
    signal opened()
    signal closed()

    onOpenChanged: {
        if (open) { shutting.stop(); opening.restart() }
        else { opening.stop(); shutting.restart() }
    }
    Component.onCompleted: if (open) opening.restart()
    // Light things move in 300 to 450 ms on an eased curve: the opening is quick out of the hit
    // and slows to its size, the closing gathers speed into its middle
    ParallelAnimation {
        id: opening
        NumberAnimation { target: portal; property: "shown"; to: 1; duration: ApStyle.ms(420); easing.type: Easing.OutCubic }
        SequentialAnimation {
            NumberAnimation { target: portal; property: "flare"; to: 1; duration: ApStyle.ms(120); easing.type: Easing.OutCubic }
            NumberAnimation { target: portal; property: "flare"; to: 0; duration: ApStyle.ms(380); easing.type: Easing.InOutQuad }
        }
        onFinished: portal.opened()
    }
    SequentialAnimation {
        id: shutting
        NumberAnimation { target: portal; property: "flare"; to: 0.6; duration: ApStyle.ms(90); easing.type: Easing.OutQuad }
        ParallelAnimation {
            NumberAnimation { target: portal; property: "shown"; to: 0; duration: ApStyle.ms(330); easing.type: Easing.InCubic }
            NumberAnimation { target: portal; property: "flare"; to: 0; duration: ApStyle.ms(330) }
        }
        ScriptAction { script: portal.closed() }
    }

    visible: shown > 0.002
    // The opening, as two flat pictures a hair above its surface: the rim with the light it
    // throws on the surface, and the dark inside over it. The rim grows a little ahead of the
    // inside, so that the portal opens as a ring of light that fills with the dark, and shuts
    // the other way round, its rim last
    component Face: Model {
        id: face
        property real grow: 1
        property bool rim: true
        source: "#Rectangle"
        // 100 units across at a scale of 1; the rim's picture is a little larger than the
        // opening for the light around it
        scale: Qt.vector3d(portal.wide * (rim ? 1.12 : 0.93) / 100 * grow, portal.size * (rim ? 1.07 : 0.955) / 100 * grow, 1)
        castsShadows: false
        receivesShadows: false
        materials: PrincipledMaterial {
            lighting: PrincipledMaterial.NoLighting
            alphaMode: PrincipledMaterial.Blend
            depthDrawMode: PrincipledMaterial.NeverDepthDraw
            baseColorMap: Texture {
                generateMipmaps: true
                mipFilter: Texture.Linear
                sourceItem: Canvas {
                    width: 224; height: 384
                    readonly property color c: portal.colour
                    onCChanged: requestPaint()
                    onPaint: {
                        const g = getContext("2d")
                        g.reset()
                        const rgba = (k, a) => "rgba(" + Math.round(c.r * 255 * k) + "," + Math.round(c.g * 255 * k) + "," + Math.round(c.b * 255 * k) + "," + a + ")"
                        g.save()
                        g.translate(width / 2, height / 2)
                        g.scale(1, height / width)
                        const r = width / 2
                        if (face.rim) {
                            // The light on the surface, the rim in the colour, nearly white where
                            // it is brightest, and nothing in the middle (the inside lies there)
                            const o = r / 1.12
                            let grad = g.createRadialGradient(0, 0, o * 0.92, 0, 0, r)
                            grad.addColorStop(0, rgba(1, 0.5))
                            grad.addColorStop(1, rgba(1, 0))
                            g.fillStyle = grad
                            g.beginPath(); g.arc(0, 0, r, 0, 2 * Math.PI); g.fill()
                            g.fillStyle = rgba(1, 1)
                            g.beginPath(); g.arc(0, 0, o, 0, 2 * Math.PI); g.fill()
                            g.fillStyle = "rgba(255,255,255,0.6)"
                            g.beginPath(); g.arc(0, 0, o * 0.965, 0, 2 * Math.PI); g.fill()
                            g.fillStyle = rgba(1, 1)
                            g.beginPath(); g.arc(0, 0, o * 0.94, 0, 2 * Math.PI); g.fill()
                        } else {
                            // The dark of the other side, lit at its edge by the rim
                            const grad = g.createRadialGradient(0, r * 0.15, r * 0.2, 0, 0, r)
                            grad.addColorStop(0, "rgba(13,15,19,1)")
                            grad.addColorStop(0.72, "rgba(21,24,30,1)")
                            grad.addColorStop(1, rgba(0.42, 1))
                            g.fillStyle = grad
                            g.beginPath(); g.arc(0, 0, r, 0, 2 * Math.PI); g.fill()
                        }
                        g.restore()
                    }
                }
            }
        }
    }
    // Painted when it first opens: most portals of the test chamber do not for hours
    property bool used: false
    onVisibleChanged: if (visible) used = true
    Loader3D {
        active: portal.used
        sourceComponent: Node {
            Face { z: 0.5; rim: true; grow: Math.pow(portal.shown, 0.55) * (1 + 0.05 * portal.flare) }
            Face { z: 0.8; rim: false; grow: Math.pow(portal.shown, 1.6) }
        }
    }
}
