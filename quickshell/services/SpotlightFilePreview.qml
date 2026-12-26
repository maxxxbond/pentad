import QtQuick
import Quickshell.Io

// One request per file. A media reply keeps its validated descriptor pinned until dismissal.
Process {
    id: job
    required property var services
    required property string uri
    readonly property string helper: services.shelf?.files?.helperPath || ''
    property var reply: null

    command: ['python3', '-IB', helper, '--hold-media']
    stdinEnabled: true
    stdout: SplitParser {
        onRead: line => {
            if (job.reply) return;
            try { job.reply = JSON.parse(line); } catch (error) { job.reply = { available: false }; }
            job.deadline.stop();
            if (!job.reply?.playbackUri) job.stdinEnabled = false;
        }
    }
    Component.onCompleted: {
        if (!uri || !helper || services.preview || services.safeMode) {
            reply = { available: false };
            return;
        }
        deadline.start();
        running = true;
    }
    onStarted: write(JSON.stringify({ quickLook: uri }) + '\n')
    onExited: {
        deadline.stop();
        if (!reply || reply.playbackUri) reply = { available: false };
    }
    property Timer deadline: Timer {
        interval: 5000
        onTriggered: {
            job.reply = { available: false };
            if (job.running) job.signal(15);
        }
    }
    Component.onDestruction: {
        deadline.stop();
        if (running) job.signal(15);
    }
}
