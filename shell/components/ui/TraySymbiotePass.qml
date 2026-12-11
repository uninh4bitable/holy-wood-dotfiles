import QtQuick

// One pass of TraySymbiote's shader: the liquid itself, or (inkPass 1) the ink over its content.
ShaderEffect {
    required property TraySymbiote symbiote
    property real inkPass: 0

    blending: true
    property size areaSize: Qt.size(width, height)
    property real vertical: symbiote.vertical ? 1 : 0
    property real trackOrigin: symbiote.trackOrigin
    property real crossMid: symbiote.crossMid
    // Only shapes the liquid while it emerges or withdraws; at rest a moving pointer redraws nothing.
    property real seedCross: symbiote.growChannel.position < 0.999 ? symbiote.seedCross : symbiote.crossMid
    property real halfAlong: symbiote.halfAlong
    property real halfCross: symbiote.halfCross
    property real spacing: Math.max(1, symbiote.spacing)
    property real grow: symbiote.growChannel.position
    property real bodyU: symbiote.bodyChannel.position
    property real leadU: symbiote.leadChannel.position
    property real leadSpeed: Math.abs(symbiote.leadChannel.velocity)
    property real drain: symbiote.drainChannel.position
    property real settle: symbiote.settleChannel.position
    property real pool: symbiote.poolChannel.position
    property vector4d tipU: Qt.vector4d(symbiote.tip0Channel.position, symbiote.tip1Channel.position,
                                        symbiote.tip2Channel.position, 0)
    property vector4d ctrlU: Qt.vector4d(symbiote.ctrl0Channel.position, symbiote.ctrl1Channel.position,
                                         symbiote.ctrl2Channel.position, symbiote.ctrl3Channel.position)
    property color baseColor: symbiote.baseColor
    property color accentColor: symbiote.accentColor
    property real aa: 1.2
    property variant content: symbiote.contentTexture
    fragmentShader: Qt.resolvedUrl("../../assets/shaders/tray-symbiote-haze.frag.qsb")
}
