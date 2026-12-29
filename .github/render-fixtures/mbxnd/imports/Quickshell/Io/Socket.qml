import QtQuick
QtObject {property string path; property bool connected:false; property var parser; signal connectionStateChanged; signal error; function write(s){} function flush(){}}