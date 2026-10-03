// THE KEYS SHEET'S WINDOW: a native panel, centred on the screen in use, over
// whatever is there -- Chrome, a full-screen app, an empty desktop. keys.sh runs it:
//
//   osascript -l JavaScript keys-panel.js <sheet file> <palette file>
//
// The sheet is keys-sheet.sh's records; the palette is NAME=#hex lines from
// claude-theme.sh. Both arrive as files, not arguments, so nothing is quoted twice.
//
// JXA, NOT A TERMINAL WINDOW: the sheet is for the moment the terminal is not open.
// osascript ships with macOS and the Cocoa bridge draws a real window, so this needs
// nothing installed and nothing built.
//
// IT CLOSES ITSELF on any key, on a click anywhere, when it stops being the key
// window, and after LIFETIME seconds regardless -- a forgotten sheet must not be a
// process that lives all day. The loop waits on the event queue a quarter-second at
// a time; it spawns nothing.

ObjC.import('Cocoa');

const LIFETIME = 120;

function readFile(path) {
    const s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
    return s.isNil() ? '' : s.js;
}

function hex(h, alpha) {
    const n = parseInt(String(h || '#888888').replace('#', ''), 16);
    return $.NSColor.colorWithSRGBRedGreenBlueAlpha(
        ((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255, alpha === undefined ? 1 : alpha);
}

function run(argv) {
    const records = readFile(argv[0]).split('\n').filter(l => l.length);
    const pal = {};
    readFile(argv[1]).split('\n').forEach(l => {
        const m = l.match(/^(CT_[A-Z_]+)=(#[0-9a-fA-F]{6})$/);
        if (m) pal[m[1]] = m[2];
    });

    const app = $.NSApplication.sharedApplication;
    // Accessory: no Dock icon, no menu bar of its own, and yabai leaves it alone.
    app.setActivationPolicy($.NSApplicationActivationPolicyAccessory);

    const mono = $.NSFont.monospacedSystemFontOfSizeWeight(17, 0);
    const monoBold = $.NSFont.monospacedSystemFontOfSizeWeight(17, 0.4);
    const head = $.NSFont.systemFontOfSizeWeight(13, 0.5);

    // --- the text: one plain string, then fonts and colours by range --------------
    // NOT an NSAttributedString built up piece by piece: this macOS's bridge has no
    // initWithString: for it (measured 2026-10-03, "is not a function"), while
    // NSTextView's setFont:range: and setTextColor:range: are there. JS string
    // lengths are UTF-16 units, as NSRange's are, so the offsets agree.
    let text = '';
    const spans = [];
    function add(s, font, color) {
        spans.push([text.length, s.length, font, color]);
        text += s;
    }

    // Column widths in characters. Modifiers line up down the whole sheet; keys line
    // up within a section, so the mouse's "drag onto a window" does not push every
    // description in the sheet to the right.
    const rows = records.map(r => r.split('|'));
    const modW = Math.max(0, ...rows.filter(r => r[0] === 'K').map(r => r[1].length));
    const keyW = [];
    let sec = 0;
    rows.forEach(r => {
        if (r[0] === 'S') sec++;
        else if (r[0] === 'K') keyW[sec] = Math.max(keyW[sec] || 0, r[2].length);
    });

    add('WINDOW KEYS', $.NSFont.systemFontOfSizeWeight(15, 0.6), hex(pal.CT_ORANGE));
    add('   any key or click closes\n', head, hex(pal.CT_DIM));
    sec = 0;
    rows.forEach(r => {
        if (r[0] === 'S') {
            sec++;
            add('\n' + r[1].toUpperCase() + '\n', head, hex(pal.CT_CYAN));
        } else if (r[0] === 'K') {
            add('  ' + r[1].padStart(modW) + ' ', monoBold, hex(pal.CT_MAGENTA));
            add(r[2].padEnd(keyW[sec]) + '   ', monoBold, hex(pal.CT_FG));
            add(r.slice(3).join('|') + '\n', mono, hex(pal.CT_FG_DARK));
        }
    });

    const view = $.NSTextView.alloc.initWithFrame($.NSMakeRect(0, 0, 4000, 4000));
    view.editable = false;
    view.selectable = false;
    view.drawsBackground = false;
    view.textContainerInset = $.NSMakeSize(0, 0);
    view.textContainer.lineFragmentPadding = 0;
    // Without these the container is the view's width, and usedRect reports 4000 points
    // of "text" for a sheet a fifth as wide.
    view.textContainer.widthTracksTextView = false;
    view.textContainer.containerSize = $.NSMakeSize(4000, 4000);
    view.string = text;
    spans.forEach(([at, len, font, color]) => {
        view.setFontRange(font, $.NSMakeRange(at, len));
        view.setTextColorRange(color, $.NSMakeRange(at, len));
    });

    // --- size it to the text, centre it on the screen with the mouse on it -------
    const pad = 28;
    view.layoutManager.ensureLayoutForTextContainer(view.textContainer);
    const used = view.layoutManager.usedRectForTextContainer(view.textContainer);
    const tw = Math.ceil(used.size.width) + 4, th = Math.ceil(used.size.height) + 4;
    const w = tw + pad * 2;
    const h = th + pad * 2;

    const mouse = $.NSEvent.mouseLocation;
    let screen = $.NSScreen.mainScreen;
    const screens = $.NSScreen.screens;
    for (let i = 0; i < screens.count; i++) {
        const f = screens.objectAtIndex(i).frame;
        if (mouse.x >= f.origin.x && mouse.x < f.origin.x + f.size.width &&
            mouse.y >= f.origin.y && mouse.y < f.origin.y + f.size.height) {
            screen = screens.objectAtIndex(i);
        }
    }
    const vf = screen.visibleFrame;
    const rect = $.NSMakeRect(vf.origin.x + (vf.size.width - w) / 2,
                              vf.origin.y + (vf.size.height - h) / 2, w, h);

    // Titled with the title bar hidden, not borderless: a borderless window cannot
    // become key, and then no key press would reach it to close it.
    const style = $.NSWindowStyleMaskTitled | $.NSWindowStyleMaskFullSizeContentView;
    const win = $.NSPanel.alloc.initWithContentRectStyleMaskBackingDefer(
        rect, style, $.NSBackingStoreBuffered, false);
    win.titlebarAppearsTransparent = true;
    win.titleVisibility = $.NSWindowTitleHidden;
    win.standardWindowButton($.NSWindowCloseButton).hidden = true;
    win.standardWindowButton($.NSWindowMiniaturizeButton).hidden = true;
    win.standardWindowButton($.NSWindowZoomButton).hidden = true;
    win.movableByWindowBackground = false;
    win.backgroundColor = hex(pal.CT_BG_DARK, 0.97);
    win.level = $.NSStatusWindowLevel;
    // On whichever space is showing, full-screen ones included.
    win.collectionBehavior = $.NSWindowCollectionBehaviorCanJoinAllSpaces |
                             $.NSWindowCollectionBehaviorFullScreenAuxiliary;
    win.title = 'cockpit-keys';

    view.frame = $.NSMakeRect(pad, pad, tw, th);
    win.contentView.addSubview(view);

    win.contentView.wantsLayer = true;
    win.contentView.layer.cornerRadius = 12;
    win.contentView.layer.borderWidth = 1.5;
    win.contentView.layer.borderColor = hex(pal.CT_ORANGE, 0.8).CGColor;

    app.activateIgnoringOtherApps(true);
    win.makeKeyAndOrderFront(null);

    // --- wait for the dismissal --------------------------------------------------
    // NOT $.NSEventMaskAny: the bridge hands it over as the STRING
    // "9223372036854775807", which as a double rounds to 2^63 -- a mask matching no
    // event type at all. The loop then took nothing, not even the activation, and
    // the panel never got the keyboard (measured 2026-10-03). Every bit a double holds
    // exactly covers every event type there is.
    const ANY = Number.MAX_SAFE_INTEGER;
    const deadline = Date.now() + LIFETIME * 1000;
    let wasKey = false;
    while (Date.now() < deadline) {
        const ev = app.nextEventMatchingMaskUntilDateInModeDequeue(
            ANY, $.NSDate.dateWithTimeIntervalSinceNow(0.25),
            $.NSDefaultRunLoopMode, true);
        if (!ev.isNil()) {
            const t = ev.type;
            if (t === $.NSEventTypeKeyDown || t === $.NSEventTypeLeftMouseDown ||
                t === $.NSEventTypeRightMouseDown) break;
            app.sendEvent(ev);
        }
        // A click in another app, Cmd-Tab, a space switch: it lost the keyboard.
        if (win.isKeyWindow) wasKey = true;
        else if (wasKey) break;
    }
    win.orderOut(null);
    return '';
}
