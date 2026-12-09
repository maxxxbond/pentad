import QtQuick
import Quickshell

// An app's own icon from a notification's icon name or path; empty when there is none, so the
// face behind it shows the app's first letter instead.
Image {
    property string icon: ""
    readonly property string resolved: {
        if (!icon) return "";
        if (Quickshell.hasThemeIcon(icon)) return Quickshell.iconPath(icon, true);
        if (icon.startsWith("file://")) return icon;
        if (icon.startsWith("/")) return "file://" + icon;
        return "";
    }
    source: resolved
    visible: resolved !== "" && status === Image.Ready
    sourceSize.width: width * 2
    sourceSize.height: height * 2
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    smooth: true
}
