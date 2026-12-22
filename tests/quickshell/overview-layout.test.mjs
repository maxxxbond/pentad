import assert from 'node:assert/strict';
import { test } from 'node:test';
import { overviewPage, fitPreview, projectWindow } from '../../quickshell/logic/overview-layout.mjs';

test('numeric pages use global IDs and named active workspace falls back to first page', () => {
    assert.deepEqual(overviewPage(13), { start: 11, ids: ['11','12','13','14','15','16','17','18','19','20'] });
    assert.deepEqual(overviewPage('special:music'), { start: 1, ids: ['1','2','3','4','5','6','7','8','9','10'] });
    assert.equal(overviewPage(10).start, 1);
    assert.equal(overviewPage(11).start, 11);
});

test('window projection preserves geometry across negative output origins', () => {
    assert.deepEqual(projectWindow(
        { x: -1820, y: 124, width: 800, height: 600 },
        { x: -1920, y: 24, width: 1600, height: 900 },
        { width: 320, height: 180 },
    ), { x: 20, y: 20, width: 160, height: 120 });
});

test('mixed monitor previews preserve portrait and ultrawide geometry inside the same box', () => {
    const box = { width: 1848, height: 720 };
    for (const [width,height] of [[1080,1920],[3440,1440],[1920,1080]]) {
        const preview = fitPreview(width,height,box.width,box.height);
        assert.ok(preview.width <= box.width + 1 && preview.height <= box.height + 1);
        assert.ok(Math.abs(preview.width / preview.height - width / height) < 0.01);
        const left = projectWindow({x:0,y:0,width:width/2,height}, {x:0,y:0,width,height}, preview);
        assert.ok(Math.abs(left.width - preview.width/2) <= 1);
    }
});

test('adjacent tiled clients keep separate half-width rectangles', () => {
    const workarea = { x: 0, y: 40, width: 1920, height: 1040 };
    const tile = { width: 202, height: 146 };
    const left = projectWindow({ x: 0, y: 40, width: 960, height: 1040 }, workarea, tile);
    const right = projectWindow({ x: 960, y: 40, width: 960, height: 1040 }, workarea, tile);
    assert.deepEqual(left, { x: 0, y: 18, width: 101, height: 110 });
    assert.deepEqual(right, { x: 101, y: 18, width: 101, height: 110 });
    assert.equal(left.x + left.width, right.x);
});

test('projection handles portrait workareas, clipping and absent geometry', () => {
    assert.deepEqual(projectWindow(
        { x: 0, y: 400, width: 600, height: 800 },
        { x: 0, y: 0, width: 900, height: 1600 },
        { width: 180, height: 160 },
    ), { x: 45, y: 40, width: 60, height: 80 });
    assert.deepEqual(projectWindow(
        { x: -100, y: -50, width: 300, height: 200 },
        { x: 0, y: 0, width: 1000, height: 500 },
        { width: 200, height: 100 },
    ), { x: 0, y: 0, width: 40, height: 30 });
    assert.deepEqual(projectWindow(
        { x: -400, y: 400, width: 600, height: 800 },
        { x: 0, y: 0, width: 900, height: 1600 },
        { width: 180, height: 160 },
    ), { x: 45, y: 40, width: 20, height: 80 });
    assert.equal(projectWindow({ x: 0, y: 0, width: 100, height: 100 },
        { x: 0, y: 0, width: 0, height: 100 }, { width: 200, height: 100 }), null);
    assert.equal(projectWindow({ x: 4000, y: 0, width: 100, height: 100 },
        { x: 0, y: 0, width: 1000, height: 500 }, { width: 200, height: 100 }), null);
});

test('board cards are equal, as large as fits, and stay inside the viewport with the Play column', async () => {
  const { overviewBoardLayout } = await import('../../quickshell/logic/overview-layout.mjs');
  const aspect = 1040 / 1920;
  const inside = (cell, w, h) => cell.x >= 0 && cell.y >= 0 && cell.x + cell.width <= w && cell.y + cell.height <= h;
  for (const [w, h] of [[2512, 1352], [1872, 1004], [1232, 700], [600, 900]]) {
    for (const count of [1, 2, 4, 6, 9]) {
      for (const games of [0, 1, 3]) {
        const board = overviewBoardLayout(w, h, { aspect, count, games, pinned: true });
        const label = [w, h, count, games].join(' ');
        assert.equal(board.cells.length, count, label);
        assert.equal(board.gameCells.length, games, label);
        for (const cell of board.cells.concat(board.gameCells, [board.search, board.add, board.footer]))
          assert.ok(inside(cell, w, h), label + ' ' + JSON.stringify(cell));
        assert.ok(board.cells.every(cell => cell.width === board.cells[0].width && cell.height === board.cells[0].height), label);
        const lowest = Math.max(...board.cells.concat(board.gameCells).map(cell => cell.y + cell.height));
        assert.ok(lowest <= board.footer.y, label + ' cards end above the footer');
        const body = board.cells[0];
        assert.ok(Math.abs((body.height - board.headerHeight - 2 * board.padding) / (body.width - 2 * board.padding) - aspect) < 0.01, label);
        if (games) assert.ok(board.gameCells[0].x >= body.x + body.width, label + ' Play stands right of the cards');
      }
    }
  }
});

test('board picks the column count that keeps cards largest and gives games their own shape', async () => {
  const { overviewBoardLayout } = await import('../../quickshell/logic/overview-layout.mjs');
  const aspect = 9 / 16;
  const four = overviewBoardLayout(1552, 838, { aspect, count: 4, games: 2 });
  assert.equal(four.columns, 2);
  assert.equal(four.rows, 2);
  assert.ok(four.play && four.play.x === four.gameCells[0].x && four.play.y === four.search.y);
  assert.equal(four.search.x, four.cells[0].x);
  assert.equal(four.add.x + four.add.width, four.cells[1].x + four.cells[1].width);
  const six = overviewBoardLayout(1552, 838, { aspect, count: 6, games: 0 });
  assert.equal(six.columns, 3);
  assert.equal(six.play, null);
  const shaped = overviewBoardLayout(1552, 838, { aspect, count: 2, games: 2, gameAspects: [3 / 4, 9 / 16] });
  const [classic, wide] = shaped.gameCells;
  assert.ok(Math.abs(classic.height / classic.width - 3 / 4) < 0.01 && Math.abs(wide.height / wide.width - 9 / 16) < 0.01);
  assert.equal(wide.y, classic.y + classic.height + shaped.gap);
  const onlyGame = overviewBoardLayout(1552, 838, { aspect, count: 0, games: 1 });
  assert.equal(onlyGame.cells.length, 0);
  assert.equal(onlyGame.play, null);
  assert.ok(onlyGame.search.width > 0);
});

test('a dragged window gets a wide drop strip under each section, for a new workspace of that kind', async () => {
  const { overviewBoardLayout } = await import('../../quickshell/logic/overview-layout.mjs');
  const aspect = 9 / 16;
  const rest = overviewBoardLayout(1552, 838, { aspect, count: 3, games: 1 });
  assert.equal(rest.newCell, null);
  assert.equal(rest.newGameCell, null);
  const drag = overviewBoardLayout(1552, 838, { aspect, count: 3, games: 1, newSpace: true, newPlay: true });
  assert.equal(drag.cells.length, 3);
  assert.equal(drag.gameCells.length, 1);
  // The strip spans the cards' width under the last row, and the Play strip spans its column.
  const lastRow = Math.max(...drag.cells.map(cell => cell.y + cell.height));
  assert.equal(drag.newCell.x, drag.cells[0].x);
  assert.equal(drag.newCell.y, lastRow + drag.gap);
  assert.equal(drag.newCell.width, Math.max(...drag.cells.map(cell => cell.x + cell.width)) - drag.cells[0].x);
  assert.ok(drag.newCell.height >= 48 && drag.newCell.height <= 96);
  assert.equal(drag.newGameCell.x, drag.gameCells[0].x);
  assert.equal(drag.newGameCell.width, drag.gameCells[0].width);
  assert.equal(drag.newGameCell.y, drag.gameCells[0].y + drag.gameCells[0].height + drag.gap);
  // With room under the cards nothing moves when the drag starts.
  const roomy = overviewBoardLayout(1872, 1004, { aspect, count: 5, games: 1 });
  const roomyDrag = overviewBoardLayout(1872, 1004, { aspect, count: 5, games: 1, newSpace: true });
  assert.deepEqual(roomyDrag.cells, roomy.cells);
  // Without room the cards shrink a little but keep their columns.
  const full = overviewBoardLayout(1872, 1004, { aspect, count: 4, games: 1 });
  const fullDrag = overviewBoardLayout(1872, 1004, { aspect, count: 4, games: 1, newSpace: true });
  assert.equal(fullDrag.columns, full.columns);
  assert.ok(fullDrag.cells[0].width < full.cells[0].width);
  assert.ok(fullDrag.newCell.y + fullDrag.newCell.height <= 1004 - fullDrag.inset);
  // With no games yet, the Play column appears for the field alone.
  const first = overviewBoardLayout(1552, 838, { aspect, count: 2, games: 0, newSpace: true, newPlay: true });
  assert.equal(first.gameCells.length, 0);
  assert.ok(first.newGameCell && first.play);
  // Every card and strip stays inside the board.
  for (const board of [drag, first, overviewBoardLayout(1552, 838, { aspect, count: 8, games: 2, newSpace: true, newPlay: true })])
    for (const cell of board.cells.concat([board.newCell], board.gameCells, [board.newGameCell]))
      assert.ok(cell.x >= 0 && cell.y >= 0 && cell.x + cell.width <= 1552 && cell.y + cell.height <= 838, JSON.stringify(cell));
});

test('the drop ghost shows the half of the window a drop splits, or the whole screen', async () => {
  const { dropGhost } = await import('../../quickshell/logic/overview-layout.mjs');
  const area = { x: 0, y: 40, width: 1920, height: 1040 };
  const clients = [
    { address: '0xa', workspaceId: '2', x: 0, y: 40, width: 1000, height: 1040 },
    { address: '0xb', workspaceId: '2', x: 1000, y: 40, width: 920, height: 1040 },
    { address: '0xm', workspaceId: '1', x: 0, y: 40, width: 1920, height: 1040 },
  ];
  assert.deepEqual(dropGhost(clients, '0xm', '2', { x: 1800, y: 500 }, area), { x: 1460, y: 40, width: 460, height: 1040 });
  assert.deepEqual(dropGhost(clients, '0xm', '2', { x: 500, y: 60 }, area), { x: 0, y: 40, width: 1000, height: 520 });
  assert.deepEqual(dropGhost(clients, '0xm', '3', { x: 500, y: 60 }, area), area);
  assert.equal(dropGhost(clients, '0xm', '3', { x: 500, y: 60 }, null), null);
});

test('crowded short board preserves readable cards and search, and can reveal every workspace', async () => {
    const { overviewBoardLayout, overviewScrollToCell } = await import('../../quickshell/logic/overview-layout.mjs');
    for (const count of [8, 12, 16, 20]) {
        const board = overviewBoardLayout(640, 360, { aspect: 9 / 16, count });
        assert.ok(board.scrolling);
        assert.equal(board.cells.length, count);
        assert.ok(board.search.width >= 150 && board.add.width >= 28);
        assert.ok(board.y + board.viewportHeight <= board.footer.y + 1);
        let y = 0;
        for (const cell of board.cells) {
            assert.ok(cell.width >= 140 && cell.height <= board.viewportHeight);
            y = overviewScrollToCell(board, cell, y);
            const top = cell.y - board.y - y;
            assert.ok(top >= -1 && top + cell.height <= board.viewportHeight + 1, JSON.stringify({ cell, y }));
        }
        assert.ok(y > 0);
        assert.equal(overviewScrollToCell(board, board.cells[0], y), 0);
    }
});

test('pinned items, Play and new-workspace drop strips stay usable on a scrollable board', async () => {
    const { overviewBoardLayout, overviewScrollToCell } = await import('../../quickshell/logic/overview-layout.mjs');
    const data = { aspect: 9 / 16, count: 20, games: 5, gameAspects: [9/16, 3/4, 9/16, 3/4, 9/16], pinned: true };
    const board = overviewBoardLayout(640, 360, data);
    assert.ok(board.scrolling && board.pinned.height > 0);
    assert.ok(board.pinned.y + board.pinned.height <= board.y && board.play.y === board.search.y);
    for (const cell of board.gameCells) {
        const y = overviewScrollToCell(board, cell, 0);
        assert.ok(cell.width >= 140 && cell.y - board.y - y + cell.height <= board.viewportHeight + 1);
    }
    const drag = overviewBoardLayout(640, 360, { ...data, newSpace: true, newPlay: true });
    assert.equal(drag.columns, board.columns);
    for (const strip of [drag.newCell, drag.newGameCell]) {
        assert.ok(strip.y >= drag.y + drag.viewportHeight);
        assert.ok(strip.y + strip.height <= 360 - drag.inset + 1 && strip.width > 0);
    }
    const playOnly = overviewBoardLayout(640, 360, { aspect: 9 / 16, count: 0, games: 20 });
    assert.ok(playOnly.scrolling && playOnly.search.width > 0 && playOnly.gameCells.every(c => c.width > 0));
});
