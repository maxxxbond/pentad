import QtQuick
import Quickshell
import Quickshell.Io
import qs.plugins
import qs.theme
import qs.services
import qs.features.sidebar
import "../logic/i18n.mjs" as I18nLogic

// Drives the file and text tools through the real sidebar, reader and file-tool helper.
// Inputs are staged copies of quickshell/tests/fixtures/file-tools inside the disposable config.
ShellRoot {
    id: root
    Component.onCompleted: Theme.resolve({ appearance: Quickshell.env('PENTAD_GALLERY_APPEARANCE') || 'dark',
        accent: Quickshell.env('PENTAD_GALLERY_ACCENT') || '#869677', fontFamily: 'Geist',
        reducedMotion: Quickshell.env('PENTAD_GALLERY_REDUCED_MOTION') === '1' })
    function helper(name) { return decodeURIComponent(Qt.resolvedUrl('helpers/' + name).toString().replace(/^file:\/\//, '')); }
    function fixture(name) { return Qt.resolvedUrl('tests/fixtures/file-tools/' + name).toString(); }
    property var fakeServices: QtObject {
        readonly property bool preview: true
        readonly property bool safeMode: true
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
        readonly property var config: QtObject { readonly property var documents: ({ layout: { widgets: [] } }) }
        readonly property var plugins: root.registry
        readonly property ToolWorkspace toolWorkspace: ToolWorkspace {}
        readonly property FileInput fileInput: FileInput { helperPath: root.helper('pentad_read_input.py') }
        readonly property FileTools fileTools: FileTools { helperPath: root.helper('pentad_file_tool.py') }
        readonly property Jobs jobs: Jobs { fileTools: root.fakeServices.fileTools; preview: true }
        readonly property ToolPreviews toolPreviews: ToolPreviews { helperPath: root.helper('pentad_shelf_preview.py') }
        // The desktop chooser cannot open headless; a fake helper answers with a staged file.
        readonly property FilePicker filePicker: FilePicker {
            helperPath: decodeURIComponent(Qt.resolvedUrl('tests/fixtures/file-tools/fake-picker.py').toString().replace(/^file:\/\//, ''))
            workspace: root.fakeServices.toolWorkspace
        }
    }
    property Plugins registry: Plugins { safeMode: true; services: root.fakeServices }
    readonly property var newTools: ['pdf', 'images', 'image-text', 'media', 'archive', 'checksum', 'translate',
        'codec', 'timestamp', 'color', 'text-case', 'yaml']
    readonly property var names: newTools.concat(['json', 'text-cleaner', 'units', 'qr'])
    property var manifests: ({})
    property var checks: []
    property int stage: 0
    property int stageTicks: 0
    property int mountIndex: 0
    property bool captureBusy: false
    property bool finished: false
    property var loadErrors: []

    FloatingWindow {
        visible: true
        implicitWidth: 428
        implicitHeight: 760
        color: Theme.tokens.surface
        SidebarView { id: sidebar; services: root.fakeServices; outputId: 'fixture-output' }
    }
    Variants {
        model: root.names
        delegate: Component {
            FileView {
                required property var modelData
                path: Qt.resolvedUrl('widgets/' + modelData + '/manifest.json')
                printErrors: false
                onLoaded: root.manifests = Object.assign({}, root.manifests, { [modelData]: JSON.parse(text()) })
                onLoadFailed: function(error) { root.loadErrors = root.loadErrors.concat([modelData + ':' + error]); }
            }
        }
    }

    function check(name, passed, detail) {
        checks = checks.concat([{ name: name, passed: !!passed, detail: passed ? undefined : String(detail === undefined ? '' : detail) }]);
        return true;
    }
    function view() {
        const host = findNamed(sidebar, 'sidebar-active-tool');
        return host && host.moduleId === fakeServices.toolWorkspace.selectedTool ? host.view : null;
    }
    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        const children = item.children || [];
        for (let index = 0; index < children.length; index++) {
            const found = findNamed(children[index], name);
            if (found) return found;
        }
        return null;
    }
    function drop(uri, toolId) {
        const offer = { formats: ['text/uri-list'], accepted: false, getDataAsString: function() { return uri + '\n'; },
            accept: function() { this.accepted = true; } };
        sidebar.handleDrop(offer, toolId);
        return offer.accepted;
    }
    function capture(suffix) {
        captureBusy = true;
        sidebar.grabToImage(function(result) {
            root.check('capture' + (suffix || '.main'), result.saveToFile(Quickshell.env('PENTAD_ARTIFACT_PATH') + (suffix || '')));
            root.captureBusy = false;
        });
        return true;
    }
    function hover(mime, value) {
        return sidebar.enterDrag({ formats: [mime], getDataAsString: function() { return value; } });
    }
    function offer(mime, value) {
        return { formats: [mime], accepted: false, getDataAsString: function() { return value; },
            accept: function() { this.accepted = true; } };
    }
    function open(id) { fakeServices.toolWorkspace.selectTool('pentad.' + id); return true; }
    // A job step: returns false while the helper is still working.
    function settled(tool) { return tool && !tool.running && (tool.result || tool.message); }
    function outputName(tool) { return tool && tool.result && tool.result.outputs && tool.result.outputs[0] ? tool.result.outputs[0].name : ''; }

    // Render-only gallery using actual production sidebar/widgets. Inputs are synthetic, local files.
    readonly property var gallery: [
      { id: 'pdf', file: 'quarterly-report.pdf', action: 'pdf.compress', options: { level: 'ebook' }, suffix: '' },
      { id: 'images', file: 'wallpaper.jpg', action: 'image.resize', options: { mode: 'side', size: '1280' }, suffix: '.images.png' },
      { id: 'image-text', file: 'sample-document.png', action: 'image.ocr', options: { language: 'eng' }, run: true, suffix: '.image-text.png' },
      { id: 'media', file: 'screen-recording.mp4', action: 'media.video', options: { quality: 'balanced', height: '1080' }, suffix: '.video-compress.png' },
      { id: 'archive', file: 'sample.zip', extra: 'documents.zip', action: 'archive.extract', suffix: '.archive-extract.png' },
      { id: 'checksum', file: 'sample.iso', action: 'checksum', options: { algorithm: 'sha256', expected: 'de65c97299f034ebdfc3b4eddc6d9fcfda18aa79ae91a17033dbe4161276f9c5' }, suffix: '.checksum.png' },
      { id: 'codec', value: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJleGFtcGxlLnRlc3QiLCJzdWIiOiJkZW1vIiwiZXhwIjoyMDAwMDAwMDAwfQ.example', setup: 'jwt', suffix: '.encode-decode.png' },
      { id: 'timestamp', value: '1765843200', suffix: '.timestamp.png' },
      { id: 'color', value: '#2bb673', setup: 'oklch', suffix: '.color-converter.png' },
      { id: 'text-case', value: 'Simple desktop tools', setup: 'camel', suffix: '.text-tools.png' },
      { id: 'json', value: '{"project":"Pentad","release":"0.5.1","features":["Search","Tools"]}', suffix: '.json-formatter.png' },
      { id: 'text-cleaner', value: '\nQuarterly notes   \nA clean line.  \n\n', suffix: '.text-cleaner.png' },
      { id: 'units', value: '42 km', suffix: '.unit-converter.png' },
      { id: 'yaml', value: 'services:\n  app:\n    image: nginx:alpine\n    ports:\n      - "8080:80"\n', setup: 'json', suffix: '.yaml.png' },
      { id: 'qr', value: 'https://pentad.one', suffix: '.qr-code.png' }
    ]
    property int galleryIndex: 0
    property int galleryPhase: 0
    property bool galleryReady: false
    function stepGallery() {
      if (!galleryReady) {
        if (Object.keys(root.manifests).length !== root.names.length) return;
        for (const name of root.names) {
          const reg = root.registry.registerManifest(root.manifests[name], Qt.resolvedUrl('widgets/' + name + '/'), true);
          root.check('manifest-' + name, reg.ok, reg.errors ? reg.errors.join('; ') : '');
        }
        galleryReady = true;
      }
      if (galleryIndex >= gallery.length) {
        // Required captures for the existing runner: real catalog and drag overlay.
        if (galleryPhase === 0) { sidebar.showCatalog(); galleryPhase++; return; }
        if (galleryPhase === 1) { if (stageTicks < 6) return; root.capture('.catalog.png'); galleryPhase++; return; }
        if (galleryPhase === 2) { root.hover('text/uri-list', root.fixture('quarterly-report.pdf') + '\\n'); galleryPhase++; stageTicks = 0; return; }
        if (galleryPhase === 3) { if (stageTicks < 8) return; root.capture('.dragmode.png'); galleryPhase++; return; }
        root.finish(); return;
      }
      const spec = gallery[galleryIndex];
      if (galleryPhase === 0) { root.open(spec.id); galleryPhase = 1; stageTicks = 0; return; }
      const tool = root.view();
      if (!tool) {
        if (stageTicks > 120) { root.check('mount-' + spec.id, false); root.finish(); }
        return;
      }
      if (galleryPhase === 1) {
        if (spec.file) {
          root.check('drop-' + spec.id, root.drop(root.fixture(spec.file), 'pentad.' + spec.id));
        } else {
          root.check('input-' + spec.id, tool.acceptInput([{kind: 'text',mimeType: 'text/plain',value: spec.value}], 'replace'));
          if (spec.setup && typeof tool.pick === 'function') tool.pick(spec.setup);
        }
        galleryPhase = 2; stageTicks = 0; return;
      }
      if (galleryPhase === 2) {
        if (spec.file) {
          if (!tool.files || !tool.files.length) {
            if (stageTicks > 140) { root.check('file-' + spec.id, false, sidebar.ingressError); root.finish(); }
            return;
          }
          if (spec.extra) {
            root.drop(root.fixture(spec.extra), 'pentad.' + spec.id);
            galleryPhase = 3; stageTicks = 0; return;
          }
          tool.selectAction(spec.action);
          for (const key of Object.keys(spec.options || {})) tool.setOption(key,spec.options[key]);
          if (spec.run) tool.start();
        } else if (spec.id === 'timestamp') tool.convert();
        galleryPhase = 4; stageTicks = 0; return;
      }
      if (galleryPhase === 3) {
        if (!tool.files || tool.files.length < 2) {
          if (stageTicks > 100) { root.check('archive-two-files',false,sidebar.ingressError); root.finish(); }
          return;
        }
        tool.selectAction(spec.action);
        galleryPhase = 4; stageTicks = 0; return;
      }
      if (galleryPhase === 4) {
        if (stageTicks < 8) return;
        if (spec.run && (!tool.result || tool.running)) {
          if (stageTicks > 240) { root.check('result-' + spec.id,false,tool.message); root.finish(); }
          return;
        }
        if (spec.id === 'yaml' && !tool.result) {
          if (stageTicks > 120) { root.check('result-yaml',false,tool.message); root.finish(); } return;
        }
        if (spec.id === 'qr' && !tool.svg) {
          if (stageTicks > 120) { root.check('result-qr',false,tool.message); root.finish(); } return;
        }
        root.check('configured-' + spec.id, !spec.file || tool.actionId === spec.action);
        if (!spec.file && !['timestamp','units','qr','yaml'].includes(spec.id)) root.check('result-' + spec.id,!!tool.result,tool.message);
        root.capture(spec.suffix);
        galleryIndex++; galleryPhase=0; stageTicks=0;
      }
    }
    function nextMount() {
        mountIndex++;
        stageTicks = 0;
        return mountIndex >= newTools.length;
    }
    function finish() {
        if (finished) return true;
        finished = true;
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.length && checks.every(item => item.passed) ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
        return true;
    }
    Timer { interval: 50; repeat: true; running: !root.finished
        property int ticks: 0
        onTriggered: {
          if (root.captureBusy) return;
          if (++ticks > 2000) { root.check('gallery-timeout',false,'scene '+root.galleryIndex+' phase '+root.galleryPhase); root.finish(); return; }
          root.stageTicks++; root.stepGallery();
        }
    }
}
