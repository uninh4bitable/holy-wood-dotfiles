import QtQuick

PathCubic {
    required property point a
    required property point b
    required property point c
    control1X: (2 * a.x + b.x) / 3; control1Y: (2 * a.y + b.y) / 3
    control2X: (a.x + 2 * b.x) / 3; control2Y: (a.y + 2 * b.y) / 3
    x: (a.x + 4 * b.x + c.x) / 6; y: (a.y + 4 * b.y + c.y) / 6
}
