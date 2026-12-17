import QtQuick
import Quickshell.Io

// One request per open sheet. Do not put potentially blocked I/O on Spotlight's
// persistent search worker, or decode the original file on Qt's shared image thread.
Process {
    id: job
    required property var services
    required property string uri
    readonly property string helper: services.shelf?.files?.helperPath || ''
    property var reply: null
    command: ['python3', '-I', helper]
    stdinEnabled: true
    stdout: StdioCollector {}
    Component.onCompleted: {
        if (!uri || !helper || services.preview || services.safeMode) {
            reply = { available: false };
            return;
        }
        deadline.start();
        running = true;
    }
    onStarted: {
        write(JSON.stringify({ quickLook: uri }));
        stdinEnabled = false;
    }
    onExited: (code, status) => {
        deadline.stop();
        if (reply) return;
        if (code === 0 && status === 0) {
            try { reply = JSON.parse(stdout.text); } catch (error) { }
        }
        if (!reply) reply = { available: false };
    }
    property Timer deadline: Timer {
        interval: 5000
        onTriggered: {
            job.reply = { available: false };
            if (job.running) job.signal(9);
        }
    }
    Component.onDestruction: {
        deadline.stop();
        if (running) job.signal(9);
    }
}
