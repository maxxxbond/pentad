// SPDX-License-Identifier: GPL-3.0-only
// Shown while the installer copies the system: a few things worth knowing on the first day with Pentad.
import QtQuick 2.15
import calamares.slideshow 1.0

Presentation {
    id: presentation

    readonly property color surface: "#0D0F0D"
    readonly property color text: "#F2F4F1"
    readonly property color muted: "#989F93"
    readonly property color accent: "#869677"

    Rectangle {
        anchors.fill: parent
        color: presentation.surface
        z: -1
    }

    Timer {
        interval: 9000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    component Fact: Slide {
        id: slide
        property string title
        property string body
        property string keys

        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 96, 560)
            spacing: 16

            Image {
                source: "logo.png"
                width: 64
                height: 64
                sourceSize: Qt.size(128, 128)
                anchors.horizontalCenter: parent.horizontalCenter
            }
            Text {
                width: parent.width
                text: slide.title
                color: presentation.text
                font.family: "Geist"
                font.pixelSize: 20
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
            Text {
                width: parent.width
                text: slide.body
                color: presentation.muted
                font.family: "Geist"
                font.pixelSize: 14
                lineHeight: 1.3
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
            Rectangle {
                visible: slide.keys.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                height: 32
                width: keysLabel.implicitWidth + 32
                radius: 16
                color: "#191D18"
                Text {
                    id: keysLabel
                    anchors.centerIn: parent
                    text: slide.keys
                    color: presentation.accent
                    font.family: "Geist"
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    Fact {
        title: "Pentad is being installed"
        body: "Arch Linux, Hyprland and Pentad are copied to your disk. It takes a few minutes; nothing needs your attention until it is done."
    }
    Fact {
        title: "Search for everything"
        body: "Tap Super: apps, files, a calculator, emoji and your clipboard history are one search away."
        keys: "Super"
    }
    Fact {
        title: "Every shortcut on one page"
        body: "Forgot a key? Pentad lists every shortcut it knows, and Settings changes them."
        keys: "Super + /"
    }
    Fact {
        title: "Settings instead of config files"
        body: "Displays, sound, network, the bar and its widgets are set in Pentad's Settings. Config files still work for those who like them."
    }
    Fact {
        title: "Updates come with the system"
        body: "Pentad comes from its own signed pacman repository, so a regular system update updates Pentad too."
        keys: "sudo pacman -Syu"
    }

    function onActivate() {
        presentation.currentSlide = 0;
    }

    function onLeave() {
    }
}
