export function fitPreview(width, height, boxWidth, boxHeight) {
    if (![width, height, boxWidth, boxHeight].every(Number.isFinite)
            || width <= 0 || height <= 0 || boxWidth <= 0 || boxHeight <= 0)
        return { width: Math.max(1, boxWidth), height: Math.max(1, boxHeight) };
    const scale = Math.min(boxWidth / width, boxHeight / height);
    return { width: Math.round(width * scale), height: Math.round(height * scale) };
}

export function overviewPage(activeNumericId) {
    const id = Number(activeNumericId);
    const start = Number.isSafeInteger(id) && id > 0 && id <= 2147483647
        ? Math.floor((id - 1) / 10) * 10 + 1 : 1;
    return { start, ids: Array.from({ length: 10 }, (_, offset) => String(start + offset)) };
}

export function projectWindow(client, workarea, tile) {
    const numbers = [client?.x, client?.y, client?.width, client?.height,
        workarea?.x, workarea?.y, workarea?.width, workarea?.height,
        tile?.width, tile?.height];
    if (!numbers.every(Number.isFinite) || client.width <= 0 || client.height <= 0
            || workarea.width <= 0 || workarea.height <= 0 || tile.width <= 0 || tile.height <= 0)
        return null;
    const scale = Math.min(tile.width / workarea.width, tile.height / workarea.height);
    const originX = (tile.width - workarea.width * scale) / 2;
    const originY = (tile.height - workarea.height * scale) / 2;
    const x0 = Math.max(0, originX, originX + (client.x - workarea.x) * scale);
    const y0 = Math.max(0, originY, originY + (client.y - workarea.y) * scale);
    const x1 = Math.min(tile.width, originX + workarea.width * scale,
        originX + (client.x + client.width - workarea.x) * scale);
    const y1 = Math.min(tile.height, originY + workarea.height * scale,
        originY + (client.y + client.height - workarea.y) * scale);
    if (x1 <= x0 || y1 <= y0) return null;
    const left = Math.max(0, Math.round(x0));
    const top = Math.max(0, Math.round(y0));
    return { x: left, y: top, width: Math.max(1, Math.round(x1) - left),
        height: Math.max(1, Math.round(y1) - top) };
}

// The board: every occupied workspace is one equal card (a header over a miniature of its monitor),
// in as few columns as keep the cards largest; games stand apart in a column of their own at the
// right, each at its window's shape. The search row spans the cards, with the new-workspace button
// at its end. `aspect` is height / width of the anchor monitor's work area, `gameAspects[i]` that
// of game i. While a window is dragged, `newSpace` and `newPlay` open a wide strip under the
// workspaces and under the Play column: empty fields that take the window to a new workspace of
// that kind (`newCell`, `newGameCell`, both null when not asked for).
export function overviewBoardLayout(width, height, options = {}) {
    // While a window is dragged a wide drop strip opens under the cards (and one under Play for a
    // game). It takes the footer's place when there is room below the cards, so nothing moves under
    // the pointer; only a board that fills the screen gives up a little height for it.
    const drop = !!(options.newSpace || options.newPlay);
    const h = Number.isFinite(height) ? Math.max(0, height) : 0;
    const strip = drop ? Math.round(Math.min(96, Math.max(48, h * 0.09))) : 0;
    const free = placeBoard(width, height, options, 0);
    if (!drop) return free;
    const bottom = Math.max(free.gridHeight, free.playHeight);
    if (!free.scrolling && free.y + bottom + free.gap + strip <= h - free.inset) return withStrips(free, options, strip);
    // Same columns as before, only a little smaller, so the cards keep their places.
    return withStrips(placeBoard(width, height, options, strip + free.gap - free.footerHeight, free.columns), options, strip);
}

function withStrips(board, options, strip) {
    // When the board scrolls, additional drag destinations stay in the fixed footer, not at
    // the end of potentially hundreds of off-screen cards.
    const bottom = board.y + board.viewportHeight + board.gap;
    // (No object rest here: Quickshell's QML engine does not parse it.)
    return Object.assign({}, board, {
        newCell: options.newSpace && board.gridWidth
            ? { x: board.x, y: board.scrolling ? bottom : board.y + board.gridHeight + board.gap, width: board.gridWidth, height: strip } : null,
        newGameCell: options.newPlay
            ? { x: board.playX, y: board.scrolling ? bottom : board.y + board.playHeight + (board.playHeight ? board.gap : 0), width: board.gameWidth, height: strip } : null,
    });
}

function placeBoard(width, height, options, reserve, fixedColumns = 0) {
    const w = Number.isFinite(width) ? Math.max(0, width) : 0;
    const h = Number.isFinite(height) ? Math.max(0, height) : 0;
    const spaceCount = Math.max(0, Math.floor(options.count) || 0);
    const gameCount = Math.max(0, Math.floor(options.games) || 0);
    // A new Play space with no games yet still needs its column.
    const count = spaceCount;
    const games = gameCount + (options.newPlay && !gameCount ? 1 : 0);
    const valid = value => Number.isFinite(value) && value > 0;
    const aspect = valid(options.aspect) ? options.aspect : 9 / 16;
    const inset = Math.min(36, Math.max(12, Math.min(w, h) * 0.025), w / 8, h / 8);
    const gap = 16;
    const padding = 8;
    const headerHeight = 40;
    const barHeight = Math.min(44, h * 0.1);
    const pinnedHeight = options.pinned ? Math.min(36, h * 0.08) : 0;
    const footerHeight = Math.min(32, h * 0.07);
    const innerWidth = Math.max(0, w - 2 * inset);
    const availableHeight = Math.max(0, h - 2 * inset - barHeight - pinnedHeight - gap - footerHeight - reserve);
    const playWidth = games ? Math.round(Math.min(456, Math.max(Math.min(240, innerWidth / 2), innerWidth * 0.28))) : 0;
    const columnGap = games && count ? Math.min(32, innerWidth / 20) : 0;
    const areaWidth = Math.max(0, innerWidth - playWidth - columnGap);

    let best = { columns: 1, rows: Math.max(1, count), cardWidth: 0 };
    const most = Math.min(Math.max(1, count), 4);
    for (let columns = fixedColumns || 1; columns <= (fixedColumns || most); columns++) {
        const rows = Math.ceil(Math.max(1, count) / columns);
        const fromWidth = (areaWidth - gap * (columns - 1)) / columns;
        const cardHeight = (availableHeight - gap * (rows - 1)) / rows;
        const fromHeight = (cardHeight - headerHeight - 2 * padding) / aspect + 2 * padding;
        const cardWidth = Math.max(0, Math.min(fromWidth, fromHeight));
        if (cardWidth > best.cardWidth + 0.5) best = { columns, rows, cardWidth };
    }
    const gameAspects = Array.from({ length: games }, (_, index) => index >= gameCount ? aspect
        : Array.isArray(options.gameAspects) && valid(options.gameAspects[index]) ? options.gameAspects[index] : 9 / 16);
    const stacked = gameAspects.reduce((sum, value) => sum + playWidth * value, 0);
    const roomForGames = Math.max(0, availableHeight - gap * Math.max(0, games - 1));
    const gameScale = stacked > roomForGames && stacked > 0 ? roomForGames / stacked : 1;
    const minTile = 140; // workspace number, status and a useful window thumbnail
    const packedGameWidth = Math.floor(playWidth * gameScale);
    const crowded = (count > 0 && best.cardWidth < Math.min(minTile, areaWidth))
        || (games > 1 && packedGameWidth < Math.min(minTile, playWidth));
    if (crowded && count) {
        // Fit columns to width, not to the total row count. Prefer a comfortably wide card on
        // small screens; if Play shares the width, don't waste a column that's still readable.
        const preferred = games ? minTile : 176;
        const columns = Math.max(1, Math.min(most, Math.floor((areaWidth + gap) / (preferred + gap))));
        best = { columns, rows: Math.ceil(count / columns), cardWidth: Math.max(0, (areaWidth - gap * (columns - 1)) / columns) };
    }
    const cardWidth = count ? Math.floor(best.cardWidth) : 0;
    const naturalHeight = Math.floor(Math.max(0, cardWidth - 2 * padding) * aspect) + headerHeight + 2 * padding;
    // A very tall monitor can letterbox within one viewport just as its child windows do.
    const cardHeight = !count ? 0 : crowded ? Math.min(naturalHeight, Math.max(headerHeight, Math.floor(availableHeight))) : naturalHeight;
    const columns = count ? Math.min(best.columns, count) : 0;
    const rows = count ? best.rows : 0;
    const gridWidth = columns ? columns * cardWidth + gap * (columns - 1) : 0;
    const gridHeight = rows ? rows * cardHeight + gap * (rows - 1) : 0;
    // Normal boards keep their old sizing. Under pressure, Play also scrolls; a long game
    // inventory must not shrink every cover to a sliver. Keep covers at their true aspect.
    const tallestGame = gameAspects.reduce((max, value) => Math.max(max, value), 0);
    const gameWidth = crowded && tallestGame
        ? Math.floor(Math.min(playWidth, availableHeight / tallestGame)) : packedGameWidth;
    const playHeight = games ? Math.floor(gameAspects.reduce((sum, a) => sum + gameWidth * a, 0)) + gap * (games - 1) : 0;
    const contentHeight = Math.max(gridHeight, playHeight);
    const viewportHeight = Math.min(contentHeight, availableHeight);
    const scrolling = contentHeight > viewportHeight + 1;

    const blockWidth = gridWidth + (gridWidth && gameWidth ? columnGap : 0) + gameWidth;
    const blockHeight = barHeight + pinnedHeight + gap + viewportHeight;
    const x = inset + Math.max(0, Math.floor((innerWidth - blockWidth) / 2));
    const y = inset + Math.max(0, Math.floor((h - 2 * inset - footerHeight - reserve - blockHeight) / 2));
    const contentY = y + barHeight + pinnedHeight + gap;
    const barWidth = gridWidth || gameWidth;
    const cells = Array.from({ length: count }, (_, index) => ({
        x: x + (index % columns) * (cardWidth + gap),
        y: contentY + Math.floor(index / columns) * (cardHeight + gap),
        width: cardWidth, height: cardHeight,
    }));
    const playX = x + (gridWidth ? gridWidth + columnGap : 0);
    let gameY = contentY;
    const gameCells = gameAspects.map(value => {
        const cell = { x: playX, y: gameY, width: gameWidth, height: Math.floor(gameWidth * value) };
        gameY += cell.height + gap;
        return cell;
    });
    return {
        inset, gap, padding, headerHeight, barHeight, pinnedHeight, footerHeight, columns, rows,
        cells, gameCells: gameCells.slice(0, gameCount),
        newCell: null, newGameCell: null,
        gridWidth, gridHeight, playX, gameWidth,
        playHeight: gameCount ? Math.floor(gameAspects.slice(0, gameCount).reduce((sum, value) => sum + gameWidth * value, 0)) + gap * (gameCount - 1) : 0,
        search: { x, y, width: Math.max(0, barWidth - barHeight - padding), height: barHeight },
        add: { x: x + Math.max(0, barWidth - barHeight), y, width: barHeight, height: barHeight },
        pinned: { x, y: y + barHeight, width: barWidth, height: pinnedHeight },
        // The Play heading stands in the search row, over its column; with no workspace cards the
        // search row has that place and the heading is not drawn.
        play: games && gridWidth ? { x: playX, y, width: gameWidth, height: barHeight } : null,
        footer: { x, y: h - inset - footerHeight, width: blockWidth, height: footerHeight },
        x, y: contentY, width: blockWidth, height: contentHeight, viewportHeight, scrolling,
    };
}

// Minimal movement to bring a selected card fully into the fixed board viewport. Pointer
// scrolling is left alone until selection or screen size really changes.
export function overviewScrollToCell(board, cell, offset = 0) {
    if (!board || !board.scrolling || !cell) return 0;
    const top = cell.y - board.y;
    const bottom = top + cell.height;
    const visible = board.viewportHeight;
    const next = top < offset || cell.height > visible ? top
        : bottom > offset + visible ? bottom - visible : offset;
    return Math.max(0, Math.min(next, board.height - visible));
}

// Inverse of projectWindow: a point in a card's canvas back to global layout coordinates.
export function unprojectPoint(point, workarea, tile) {
    const numbers = [point?.x, point?.y, workarea?.x, workarea?.y, workarea?.width, workarea?.height,
        tile?.width, tile?.height];
    if (!numbers.every(Number.isFinite) || workarea.width <= 0 || workarea.height <= 0
            || tile.width <= 0 || tile.height <= 0)
        return null;
    const scale = Math.min(tile.width / workarea.width, tile.height / workarea.height);
    const originX = (tile.width - workarea.width * scale) / 2;
    const originY = (tile.height - workarea.height * scale) / 2;
    const x = Math.min(workarea.width, Math.max(0, (point.x - originX) / scale));
    const y = Math.min(workarea.height, Math.max(0, (point.y - originY) / scale));
    return { x: workarea.x + x, y: workarea.y + y };
}

function nearestTiledClient(clients, movedAddress, workspaceId, point) {
    if (!Array.isArray(clients) || !point || !Number.isFinite(point.x) || !Number.isFinite(point.y)) return null;
    const workspace = String(workspaceId);
    let target = null;
    let nearest = Infinity;
    for (const client of clients) {
        if (!client || client.address === movedAddress || String(client.workspaceId) !== workspace
                || client.mapped === false || client.hidden || client.pinned || client.floating || client.fullscreen
                || !Number.isFinite(client.x) || !Number.isFinite(client.y)
                || !Number.isFinite(client.width) || !Number.isFinite(client.height)
                || client.width <= 0 || client.height <= 0) continue;
        const dx = Math.max(client.x - point.x, 0, point.x - (client.x + client.width));
        const dy = Math.max(client.y - point.y, 0, point.y - (client.y + client.height));
        const distance = dx * dx + dy * dy;
        // Ties keep the first client, just as a stable sort would.
        if (!target || distance < nearest) {
            nearest = distance;
            target = client;
            if (distance === 0) break;
        }
    }
    return target;
}

function dropDirection(target, point) {
    const nx = (point.x - (target.x + target.width / 2)) / target.width;
    const ny = (point.y - (target.y + target.height / 2)) / target.height;
    return Math.abs(nx) >= Math.abs(ny) ? (nx < 0 ? 'l' : 'r') : (ny < 0 ? 'u' : 'd');
}

// Where a dropped tiled window should land: next to the tiled window under the drop point
// (or the nearest one), on the side of that window the point is closest to.
export function dropPlacement(clients, movedAddress, workspaceId, point) {
    const target = nearestTiledClient(clients, movedAddress, workspaceId, point);
    return target ? { target: target.address, direction: dropDirection(target, point) } : null;
}

// Where a dragged window will land on a workspace, in global coordinates, so the card can show it
// before the drop: the half of the tiled window it splits (see dropPlacement), or the whole work
// area when the workspace has no tiled window to split.
export function dropGhost(clients, movedAddress, workspaceId, point, workarea) {
    const area = workarea && [workarea.x, workarea.y, workarea.width, workarea.height].every(Number.isFinite)
        ? { x: workarea.x, y: workarea.y, width: workarea.width, height: workarea.height } : null;
    const target = nearestTiledClient(clients, movedAddress, workspaceId, point);
    if (!target) return area;
    const halfWidth = Math.round(target.width / 2), halfHeight = Math.round(target.height / 2);
    switch (dropDirection(target, point)) {
    case 'l': return { x: target.x, y: target.y, width: halfWidth, height: target.height };
    case 'r': return { x: target.x + target.width - halfWidth, y: target.y, width: halfWidth, height: target.height };
    case 'u': return { x: target.x, y: target.y, width: target.width, height: halfHeight };
    default: return { x: target.x, y: target.y + target.height - halfHeight, width: target.width, height: halfHeight };
    }
}
