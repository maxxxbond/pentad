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
// of game i. While a window is dragged, `newSpace` and `newPlay` make room for one more card at the
// end of the workspaces and of the Play column: empty fields that take the window to a new workspace
// of that kind (`newCell`, `newGameCell`, both null when not asked for).
export function overviewBoardLayout(width, height, options = {}) {
    const w = Number.isFinite(width) ? Math.max(0, width) : 0;
    const h = Number.isFinite(height) ? Math.max(0, height) : 0;
    const spaceCount = Math.max(0, Math.floor(options.count) || 0);
    const gameCount = Math.max(0, Math.floor(options.games) || 0);
    const count = spaceCount + (options.newSpace ? 1 : 0);
    const games = gameCount + (options.newPlay ? 1 : 0);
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
    const availableHeight = Math.max(0, h - 2 * inset - barHeight - pinnedHeight - gap - footerHeight);
    const playWidth = games ? Math.round(Math.min(456, Math.max(Math.min(240, innerWidth / 2), innerWidth * 0.28))) : 0;
    const columnGap = games && count ? Math.min(32, innerWidth / 20) : 0;
    const areaWidth = Math.max(0, innerWidth - playWidth - columnGap);

    let best = { columns: 1, rows: Math.max(1, count), cardWidth: 0 };
    for (let columns = 1; columns <= Math.min(Math.max(1, count), 4); columns++) {
        const rows = Math.ceil(Math.max(1, count) / columns);
        const fromWidth = (areaWidth - gap * (columns - 1)) / columns;
        const cardHeight = (availableHeight - gap * (rows - 1)) / rows;
        const fromHeight = (cardHeight - headerHeight - 2 * padding) / aspect + 2 * padding;
        const cardWidth = Math.max(0, Math.min(fromWidth, fromHeight));
        if (cardWidth > best.cardWidth + 0.5) best = { columns, rows, cardWidth };
    }
    const cardWidth = count ? Math.floor(best.cardWidth) : 0;
    const cardHeight = count ? Math.floor(Math.max(0, cardWidth - 2 * padding) * aspect) + headerHeight + 2 * padding : 0;
    const columns = count ? Math.min(best.columns, count) : 0;
    const rows = count ? best.rows : 0;
    const gridWidth = columns ? columns * cardWidth + gap * (columns - 1) : 0;
    const gridHeight = rows ? rows * cardHeight + gap * (rows - 1) : 0;

    // Game cards share the column's width; when they would not fit its height they all shrink.
    // The new Play field takes the screen's shape, as a game that fills it would.
    const gameAspects = Array.from({ length: games }, (_, index) => index >= gameCount ? aspect
        : Array.isArray(options.gameAspects) && valid(options.gameAspects[index]) ? options.gameAspects[index] : 9 / 16);
    const stacked = gameAspects.reduce((sum, value) => sum + playWidth * value, 0);
    const roomForGames = Math.max(0, availableHeight - gap * Math.max(0, games - 1));
    const gameScale = stacked > roomForGames && stacked > 0 ? roomForGames / stacked : 1;
    const gameWidth = Math.floor(playWidth * gameScale);
    const playHeight = games ? Math.floor(stacked * gameScale) + gap * (games - 1) : 0;

    const blockWidth = gridWidth + (gridWidth && gameWidth ? columnGap : 0) + gameWidth;
    const blockHeight = barHeight + pinnedHeight + gap + Math.max(gridHeight, playHeight);
    const x = inset + Math.max(0, Math.floor((innerWidth - blockWidth) / 2));
    const y = inset + Math.max(0, Math.floor((h - 2 * inset - footerHeight - blockHeight) / 2));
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
        cells: cells.slice(0, spaceCount), gameCells: gameCells.slice(0, gameCount),
        newCell: options.newSpace ? cells[spaceCount] : null,
        newGameCell: options.newPlay ? gameCells[gameCount] : null,
        search: { x, y, width: Math.max(0, barWidth - barHeight - padding), height: barHeight },
        add: { x: x + Math.max(0, barWidth - barHeight), y, width: barHeight, height: barHeight },
        pinned: { x, y: y + barHeight, width: barWidth, height: pinnedHeight },
        // The Play heading stands in the search row, over its column; with no workspace cards the
        // search row has that place and the heading is not drawn.
        play: games && gridWidth ? { x: playX, y, width: gameWidth, height: barHeight } : null,
        footer: { x, y: h - inset - footerHeight, width: blockWidth, height: footerHeight },
        x, y: contentY, width: blockWidth, height: Math.max(gridHeight, playHeight),
    };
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

// Where a dropped tiled window should land: next to the tiled window under the drop point
// (or the nearest one), on the side of that window the point is closest to.
export function dropPlacement(clients, movedAddress, workspaceId, point) {
    if (!Array.isArray(clients) || !point || !Number.isFinite(point.x) || !Number.isFinite(point.y)) return null;
    const candidates = clients.filter(client => client && client.address !== movedAddress
        && String(client.workspaceId) === String(workspaceId) && client.mapped !== false && !client.hidden
        && !client.floating && !client.fullscreen
        && [client.x, client.y, client.width, client.height].every(Number.isFinite)
        && client.width > 0 && client.height > 0);
    if (!candidates.length) return null;
    const distance = client => {
        const dx = Math.max(client.x - point.x, 0, point.x - (client.x + client.width));
        const dy = Math.max(client.y - point.y, 0, point.y - (client.y + client.height));
        return dx * dx + dy * dy;
    };
    const target = candidates.slice().sort((a, b) => distance(a) - distance(b))[0];
    const nx = (point.x - (target.x + target.width / 2)) / target.width;
    const ny = (point.y - (target.y + target.height / 2)) / target.height;
    const direction = Math.abs(nx) >= Math.abs(ny) ? (nx < 0 ? 'l' : 'r') : (ny < 0 ? 'u' : 'd');
    return { target: target.address, direction };
}
