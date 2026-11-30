// Offline reference data. Pentad defaults: defaults/hyprland-quickshell.lua;
// contextual shortcuts: shell/SpotlightHost.qml and features/overview/OverviewWindow.qml.
// Standard application commands (no plugin mappings):
// https://neovim.io/doc/user/quickref/
// https://neovim.io/doc/user/windows/
// https://support.mozilla.org/en-US/kb/keyboard-shortcuts-perform-firefox-tasks-quickly
// https://support.google.com/chrome/answer/157179
import { splitKeys } from './keybinds.mjs';
import { english } from './i18n.mjs';

const catalog = [
    { id: 'pentad', label: 'Pentad', groups: [
        ['defaults', 'Default global keys · may be remapped', [
            [['Super'], 'Application search on release'],
            [['Super', 'Space'], 'Open search'],
            [['Super', 'V'], 'Clipboard history'],
            [['Super', '.'], 'Emoji picker'],
            [['Super', '/'], 'Cheatsheets'],
            [['Super', 'Tab'], 'Window overview'],
            [['Alt', 'Tab'], 'Next window'],
            [['Alt', 'Shift', 'Tab'], 'Previous window'],
            [['Alt', 'code:49'], 'Next application window (physical key 49)'],
            [['Alt', 'Shift', 'code:49'], 'Previous application window (physical key 49)'],
        ]],
        ['search', 'Inside Spotlight search', [
            [['↓ / ↑'], 'Next / previous result'],
            [['Enter'], 'Open selected result'],
            [['Ctrl', 'K'], 'Result actions'],
            [['Ctrl', 'Space'], 'Result details'],
            [['Ctrl', 'Shift', 'P'], 'Pin result'],
            [['Alt', '1…9'], 'Open result by number'],
            [['Ctrl', 'Delete'], 'Delete selected clipboard entry'],
            [['Esc'], 'Go back or close search'],
        ]],
        ['overview', 'Inside window overview', [
            [['← / ↑ / → / ↓'], 'Select a window'],
            [['Enter'], 'Focus selected window'],
            [['M'], 'Choose where to move the window'],
            [['Ctrl', '← / →'], 'Previous / next workspace'],
            [['PageUp / PageDown'], 'Previous / next page'],
            [['Esc'], 'Close overview'],
        ]],
    ]},
    { id: 'neovim', label: 'Neovim', groups: [
        ['modes', 'Modes · Neovim defaults', [
            [['Esc'], 'Return to Normal mode'],
            [['i / a'], 'Insert before / after cursor'],
            [['o / O'], 'New line below / above'],
            [['v / V'], 'Select characters / lines'],
            [['Ctrl', 'V'], 'Block selection'],
            [[':'], 'Command line'],
        ]],
        ['motion', 'Movement · Normal mode', [
            [['h / j / k / l'], 'Left / down / up / right'],
            [['w / b'], 'Next / previous word'],
            [['0 / $'], 'Line start / end'],
            [['gg / G'], 'First / last line'],
            [['Ctrl', 'd / u'], 'Half screen down / up'],
            [['%'], 'Matching bracket'],
        ]],
        ['edit', 'Editing · Normal mode', [
            [['x'], 'Delete character'],
            [['dd'], 'Cut line'],
            [['yy'], 'Yank line into register'],
            [['p / P'], 'Put after / before'],
            [['ciw'], 'Change word under cursor'],
            [['u'], 'Undo change'],
            [['Ctrl', 'r'], 'Redo change'],
            [['.'], 'Repeat last change'],
        ]],
        ['find', 'Search · Normal mode', [
            [['/text ↵'], 'Search forward'],
            [['?text ↵'], 'Search backward'],
            [['n / N'], 'Next / previous match'],
            [['*'], 'Find word under cursor'],
            [[':noh ↵'], 'Clear match highlighting'],
        ]],
        ['files', 'Files and windows · finish commands with Enter', [
            [[':w'], 'Write file'],
            [[':q'], 'Close window if unchanged'],
            [[':wq'], 'Write and close'],
            [[':q!'], 'Close and discard changes'],
            [[':e file'], 'Edit file'],
            [[':split / :vsplit'], 'Horizontal / vertical split'],
            [['Ctrl+w', 'w'], 'Next window (sequence)'],
            [[':bn / :bp'], 'Next / previous buffer'],
            [[':help'], 'Built-in help'],
        ]],
    ]},
    { id: 'browser', label: 'Browser', groups: [
        ['tabs', 'Tabs · Firefox / Chromium on Linux', [
            [['Ctrl', 'T'], 'New tab'],
            [['Ctrl', 'W'], 'Close tab'],
            [['Ctrl', 'Shift', 'T'], 'Restore closed tab'],
            [['Ctrl', 'PageDown'], 'Tab to the right'],
            [['Ctrl', 'PageUp'], 'Tab to the left'],
            [['Ctrl', 'N'], 'New window'],
        ]],
        ['navigation', 'Navigation', [
            [['Ctrl', 'L'], 'Address bar'],
            [['Alt', '← / →'], 'Back / forward'],
            [['Ctrl', 'R'], 'Reload page'],
            [['Ctrl', 'Shift', 'R'], 'Reload bypassing cache'],
            [['Esc'], 'Stop loading'],
            [['Ctrl', 'F'], 'Find on page'],
            [['Ctrl', 'G'], 'Next match'],
        ]],
        ['page', 'Page', [
            [['Ctrl', '+ / −'], 'Zoom in / out'],
            [['Ctrl', '0'], 'Reset zoom'],
            [['Ctrl', 'D'], 'Bookmark page'],
            [['Ctrl', 'H'], 'Browsing history'],
            [['Ctrl', 'J'], 'Downloads'],
            [['Ctrl', 'P'], 'Print'],
            [['Ctrl', 'S'], 'Save page'],
        ]],
    ]},
    { id: 'git', label: 'Git', groups: [
        ['inspect', 'Inspect · after git, Enter runs', [
            [['status'], 'Working tree and staging status'],
            [['diff'], 'Unstaged changes'],
            [['diff', '--staged'], 'Changes staged for commit'],
            [['log', '--oneline'], 'Compact commit history'],
            [['show'], 'Latest commit and its changes'],
            [['branch'], 'Local branches'],
            [['remote', '-v'], 'Remote repository addresses'],
        ]],
        ['work', 'Working changes · after git', [
            [['add', 'file'], 'Stage a file'],
            [['add', '-p'], 'Choose hunks to stage'],
            [['restore', '--staged', 'file'], 'Unstage a file, keeping edits'],
            [['commit'], 'Commit staged changes'],
            [['commit', '-s'], 'Commit with DCO sign-off'],
            [['stash', 'push'], 'Stash changes to tracked files'],
            [['stash', 'list'], 'List stashed changes'],
            [['stash', 'apply'], 'Apply latest stash, retaining it'],
        ]],
        ['branches', 'Branches and sync · after git', [
            [['switch', 'branch'], 'Switch to an existing branch'],
            [['switch', '-c', 'name'], 'Create and switch to a branch'],
            [['fetch'], 'Fetch remote history without merging'],
            [['pull', '--ff-only'], 'Update only with a fast-forward'],
            [['merge', 'branch'], 'Merge named branch into current branch'],
            [['push'], 'Publish commits to configured remote branch'],
            [['stash', 'pop'], 'Apply latest stash and drop it'],
            [['tag', 'name'], 'Tag the current commit'],
        ]],
        ['history', 'History and undo · after git', [
            [['log', '--graph', '--oneline'], 'Branch history as a graph'],
            [['blame', 'file'], 'Who last changed each line of a file'],
            [['restore', 'file'], 'Discard unstaged edits to a file (irreversible)'],
            [['commit', '--amend'], 'Amend the last commit while unpublished'],
            [['revert', 'commit'], 'New commit that undoes the given one'],
            [['reset', '--soft', 'HEAD~1'], 'Undo the last commit, keeping changes staged'],
            [['cherry-pick', 'commit'], 'Copy the given commit onto the current branch'],
            [['reflog'], 'HEAD movement log for recovering lost work'],
        ]],
        ['start', 'Getting started · after git', [
            [['init'], 'Create a repository in the current directory'],
            [['clone', 'url'], 'Copy a remote repository'],
            [['config', '--global', 'user.name', 'name'], 'Set the commit author name'],
            [['config', '--global', 'user.email', 'email'], 'Set the commit author email'],
        ]],
    ]},
    { id: 'terminal', label: 'Terminal', groups: [
        ['edit', 'Bash / Zsh · Emacs editing mode', [
            [['Ctrl', 'A'], 'Start of command line'],
            [['Ctrl', 'E'], 'End of command line'],
            [['Ctrl', 'B / F'], 'One character backward / forward'],
            [['Alt', 'B / F'], 'One word backward / forward'],
            [['Ctrl', 'U'], 'Bash: cut to start; Zsh: cut whole line'],
            [['Ctrl', 'K'], 'Cut to end of line'],
            [['Ctrl', 'W'], 'Cut previous word'],
            [['Ctrl', 'Y'], 'Yank cut text'],
            [['Ctrl', 'T'], 'Transpose adjacent characters'],
            [['Tab'], 'Complete command or path'],
        ]],
        ['history', 'History · Bash / Zsh in Emacs mode', [
            [['↑ / ↓'], 'Previous / next command'],
            [['Ctrl', 'R'], 'Search history backward'],
            [['Ctrl', 'G'], 'Cancel history search'],
            [['Ctrl', 'L'], 'Clear display and redraw line'],
        ]],
        ['process', 'Process control · typical terminal', [
            [['Ctrl', 'C'], 'Interrupt foreground command'],
            [['Ctrl', 'Z'], 'Suspend foreground command'],
            [['Ctrl', 'D'], 'On empty line: EOF, usually exit'],
        ]],
        ['commands', 'Shell commands · finish with Enter', [
            [['jobs'], 'List jobs in current shell'],
            [['fg'], 'Resume current job in foreground'],
            [['bg'], 'Resume current job in background'],
            [['pwd'], 'Show current directory'],
            [['cd', '-'], 'Return to previous directory'],
        ]],
    ]},
    { id: 'kitty', label: 'kitty', groups: [
        ['clipboard', 'Clipboard · kitty defaults', [
            [['Ctrl', 'Shift', 'C'], 'Copy selection'],
            [['Ctrl', 'Shift', 'V'], 'Paste from clipboard'],
            [['Ctrl', 'Shift', 'S'], 'Paste selection'],
            [['Shift', 'Insert'], 'Paste selection'],
        ]],
        ['scroll', 'Scrolling and output history', [
            [['Ctrl', 'Shift', '↑ / ↓'], 'Line up / down'],
            [['Ctrl', 'Shift', 'PageUp / PageDown'], 'Page up / down'],
            [['Ctrl', 'Shift', 'Home / End'], 'To the top / bottom of history'],
            [['Ctrl', 'Shift', 'Z / X'], 'Previous / next prompt (needs shell integration)'],
            [['Ctrl', 'Shift', 'H'], 'Scrollback in a pager'],
            [['Ctrl', 'Shift', 'G'], 'Last command output in a pager (needs shell integration)'],
        ]],
        ['windows', 'Windows and layouts', [
            [['Ctrl', 'Shift', 'Enter'], 'New window in the current tab'],
            [['Ctrl', 'Shift', 'N'], 'New OS window'],
            [['Ctrl', 'Shift', 'W'], 'Close window'],
            [['Ctrl', 'Shift', '] / ['], 'Next / previous window'],
            [['Ctrl', 'Shift', 'F / B'], 'Move window forward / backward'],
            [['Ctrl', 'Shift', '1…9'], 'Go to window by number'],
            [['Ctrl', 'Shift', 'R'], 'Resize window with keys'],
            [['Ctrl', 'Shift', 'L'], 'Next window layout'],
        ]],
        ['tabs', 'Tabs', [
            [['Ctrl', 'Shift', 'T'], 'New tab'],
            [['Ctrl', 'Shift', 'Q'], 'Close tab'],
            [['Ctrl', 'Shift', '→ / ←'], 'Next / previous tab'],
            [['Ctrl', 'Shift', '. / ,'], 'Move tab forward / backward'],
            [['Ctrl', 'Shift', 'Alt', 'T'], 'Set tab title'],
        ]],
        ['font', 'Font and window', [
            [['Ctrl', 'Shift', '+'], 'Increase font size'],
            [['Ctrl', 'Shift', '−'], 'Decrease font size'],
            [['Ctrl', 'Shift', 'Backspace'], 'Reset font size'],
            [['Ctrl', 'Shift', 'F11'], 'Toggle fullscreen'],
            [['Ctrl', 'Shift', 'F10'], 'Toggle maximized'],
        ]],
        ['actions', 'Text actions and configuration', [
            [['Ctrl', 'Shift', 'E'], 'Pick a link by hint and open it'],
            [['Ctrl', 'Shift', 'P', 'F'], 'Pick a path by hint and insert it (sequence)'],
            [['Ctrl', 'Shift', 'U'], 'Enter a Unicode character'],
            [['Ctrl', 'Shift', 'Delete'], 'Clear and reset the terminal'],
            [['Ctrl', 'Shift', 'F2'], 'Open kitty.conf'],
            [['Ctrl', 'Shift', 'F5'], 'Reload kitty.conf'],
        ]],
    ]},
];

function translator(text) {
    return typeof text === 'function' ? text : english.text;
}

export function sheets(text) {
    const tr = translator(text);
    return catalog.map(function(sheet) { return { id: sheet.id, label: tr(sheet.label) }; });
}

export function groupsFor(id, text) {
    const tr = translator(text);
    const sheet = catalog.find(function(item) { return item.id === id; });
    if (!sheet) return [];
    return sheet.groups.map(function(group) {
        return {
            id: sheet.id + '-' + group[0],
            label: tr(group[1]),
            search: [sheet.label, tr(sheet.label), group[1], tr(group[1])].join(' ').toLowerCase(),
            binds: group[2].map(function(row) {
                const parts = splitKeys(row[0]);
                return {
                    keys: row[0].slice(), description: tr(row[1]), described: true, lua: false,
                    mods: parts.mods, key: parts.key, duplicate: false,
                    search: [row[0].join(' '), row[0].join('+'), row[1], tr(row[1])].join(' ').toLowerCase(),
                };
            }),
        };
    });
}

export function sheetIds() {
    return catalog.map(function(sheet) { return sheet.id; });
}

const MAX_WINDOW_TEXT = 200;
const BROWSER_CLASSES = ['firefox', 'librewolf', 'zen', 'floorp', 'chromium', 'chrome', 'brave', 'vivaldi', 'opera',
    'epiphany', 'qutebrowser'];
const TERMINAL_CLASSES = ['foot', 'footclient', 'alacritty', 'org.wezfurlong.wezterm', 'com.mitchellh.ghostty', 'ghostty',
    'konsole', 'org.kde.konsole', 'gnome-terminal-server', 'org.gnome.ptyxis', 'xterm', 'st', 'st-256color',
    'xfce4-terminal', 'tilix', 'terminator'];

function windowText(value) {
    try { return String(value || '').slice(0, MAX_WINDOW_TEXT); }
    catch (error) { return ''; }
}

// The id of the reference sheet that fits the focused window, '' when none does. The class and the
// title come from arbitrary applications, so both are capped and nothing here throws.
export function sheetForWindow(windowClass, title) {
    const cls = windowText(windowClass).toLowerCase();
    const caption = windowText(title);
    const terminal = cls === 'kitty' || TERMINAL_CLASSES.indexOf(cls) >= 0;
    let id = '';
    // Only a terminal's title names the program inside it; a browser tab about vim is not Neovim.
    if (cls === 'neovide' || (terminal && /(^|[\s:\-–—(])n?vim(\s|$|[:\-–—)])/i.test(caption))) id = 'neovim';
    else if (cls === 'kitty') id = 'kitty';
    // Short names match a whole word of the class only, so `zen` is not found in `zenity`.
    else if (BROWSER_CLASSES.some(function(name) {
        return name.length > 5 ? cls.indexOf(name) >= 0 : cls.split(/[^a-z0-9]+/).indexOf(name) >= 0;
    })) id = 'browser';
    else if (TERMINAL_CLASSES.indexOf(cls) >= 0) id = 'terminal';
    return sheetIds().indexOf(id) >= 0 ? id : '';
}
