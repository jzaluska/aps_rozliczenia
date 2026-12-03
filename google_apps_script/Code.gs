/**
 * APS Rozliczenia — Two-way Google Sheets Sync Bridge (Apps Script Web App)
 *
 * Installation (1-2 minutes):
 * 1. Open your Google Sheet -> Extensions (Rozszerzenia) -> Apps Script.
 * 2. Delete default code and paste this entire script.
 * 3. (Optional) Set API_TOKEN below to any password and enter the same password in the app.
 * 4. Click Deploy (Wdroz) -> New deployment (Nowe wdrozenie) -> Web app (Aplikacja internetowa).
 *    - Execute as (Wykonaj jako): Me (Ja)
 *    - Who has access (Kto ma dostep): Anyone (Kazdy)
 * 5. Authorize once and paste the generated Web App URL (/exec) into APS Rozliczenia.
 */

const DEFAULT_GID = 1200400097;
const API_TOKEN = ''; // Optional shared secret (leave empty or set the same value in the app)

// Truck-level columns that are merged vertically when a truck has multiple goods rows.
// Column O ("dok") and goods columns ("towar", "ilosc palet", "cena") stay unmerged per row.
const MERGEABLE_FIELD_KEYS = [
  'id',
  'data_zaladunku',
  'dostawca',
  'firma_transportowa',
  'stawka_za_fracht_euro',
  'nr_rej_auta',
  'fv_za_transport',
  'data_rozladunku',
  'agencja_celna',
  'fv_od_agencji',
  'sad',
  'zc_299_291',
  'uwagi',
];

function doGet(e) {
  try {
    const params = (e && e.parameter) || {};
    if (!isAuthorized_(params.token)) {
      return jsonResponse_({ ok: false, error: 'Nieprawidlowy token dostepu (API_TOKEN).' });
    }

    const gid = params.gid ? Number(params.gid) : DEFAULT_GID;
    const sheet = getTargetSheet_(gid);
    if (!sheet) {
      return jsonResponse_({ ok: false, error: 'Nie znaleziono arkusza o gid=' + gid });
    }

    if (params.action === 'ping') {
      return jsonResponse_({
        ok: true,
        sheetName: sheet.getName(),
        gid: sheet.getSheetId(),
        rowCount: Math.max(0, sheet.getLastRow() - 1),
      });
    }

    return jsonResponse_(readSheetPayload_(sheet));
  } catch (err) {
    return jsonResponse_({ ok: false, error: String(err && err.message ? err.message : err) });
  }
}

function doPost(e) {
  const lock = LockService.getDocumentLock();
  if (!lock.tryLock(15000)) {
    return jsonResponse_({ ok: false, error: 'Arkusz jest aktualnie aktualizowany. Sprobuj za chwile.' });
  }

  try {
    const raw = (e && e.postData && e.postData.contents) ? e.postData.contents : '{}';
    const payload = JSON.parse(raw);

    if (!isAuthorized_(payload.token)) {
      return jsonResponse_({ ok: false, error: 'Nieprawidlowy token dostepu (API_TOKEN).' });
    }

    const gid = payload.gid ? Number(payload.gid) : DEFAULT_GID;
    const sheet = getTargetSheet_(gid);
    if (!sheet) {
      return jsonResponse_({ ok: false, error: 'Nie znaleziono arkusza o gid=' + gid });
    }

    const result = writeTrucksToSheet_(
      sheet,
      Array.isArray(payload.trucks) ? payload.trucks : [],
      Array.isArray(payload.keepIds) ? payload.keepIds : null,
      Boolean(payload.deleteMissing)
    );
    return jsonResponse_(result);
  } catch (err) {
    return jsonResponse_({ ok: false, error: String(err && err.message ? err.message : err) });
  } finally {
    lock.releaseLock();
  }
}

function isAuthorized_(token) {
  if (!API_TOKEN) return true;
  return String(token || '') === API_TOKEN;
}

function jsonResponse_(obj) {
  return ContentService
    .createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}

function getTargetSheet_(gid) {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  const sheets = ss.getSheets();
  for (let i = 0; i < sheets.length; i++) {
    if (sheets[i].getSheetId() === gid) return sheets[i];
  }
  return ss.getActiveSheet();
}

function normalizeHeader_(text) {
  return String(text || '')
    .trim()
    .toLowerCase()
    .replace(/ą/g, 'a')
    .replace(/ć/g, 'c')
    .replace(/ę/g, 'e')
    .replace(/ł/g, 'l')
    .replace(/ń/g, 'n')
    .replace(/ó/g, 'o')
    .replace(/ś/g, 's')
    .replace(/ź/g, 'z')
    .replace(/ż/g, 'z')
    .replace(/\s+/g, ' ');
}

/**
 * Maps row-1 headers to 1-based column indices.
 * Unmapped columns (e.g. col A notes and hidden col J) are intentionally skipped.
 */
function buildColumnMap_(headers) {
  const map = {};
  for (let i = 0; i < headers.length; i++) {
    const h = normalizeHeader_(headers[i]);
    const col = i + 1;
    if (h === 'nr auta' || h === 'nr_auta' || h === 'id') map.id = col;
    else if (h.indexOf('data zaladunku') === 0) map.data_zaladunku = col;
    else if (h === 'dostawca') map.dostawca = col;
    else if (h === 'towar') map.towar = col;
    else if (h.indexOf('ilosc palet') === 0) map.ilosc_palet = col;
    else if (h === 'cena') map.cena = col;
    else if (h.indexOf('firma transportowa') === 0) map.firma_transportowa = col;
    else if (h.indexOf('stawka za fracht') === 0) map.stawka_za_fracht_euro = col;
    else if (h.indexOf('nr rej') === 0) map.nr_rej_auta = col;
    else if (h.indexOf('fv za transport') === 0) map.fv_za_transport = col;
    else if (h.indexOf('data rozladunku') === 0) map.data_rozladunku = col;
    else if (h.indexOf('agencja celna') === 0) map.agencja_celna = col;
    else if (h === 'dok') map.dok = col;
    else if (h.indexOf('fv od agencji') === 0) map.fv_od_agencji = col;
    else if (h === 'sad') map.sad = col;
    else if (h.indexOf('zc ') === 0 || h.indexOf('zc_') === 0) map.zc_299_291 = col;
    else if (h === 'uwagi') map.uwagi = col;
  }
  return map;
}

function serializeCell_(value, tz) {
  if (value === null || value === undefined) return '';
  if (Object.prototype.toString.call(value) === '[object Date]' && !isNaN(value.getTime())) {
    return Utilities.formatDate(value, tz, 'yyyy-MM-dd');
  }
  if (typeof value === 'boolean') return value;
  return String(value);
}

function readSheetPayload_(sheet) {
  const lastRow = sheet.getLastRow();
  const lastCol = sheet.getLastColumn();
  if (lastRow < 1 || lastCol < 1) {
    return {
      ok: true,
      sheetName: sheet.getName(),
      gid: sheet.getSheetId(),
      headers: [],
      rows: [],
      fetchedAt: new Date().toISOString(),
    };
  }

  const tz = SpreadsheetApp.getActiveSpreadsheet().getSpreadsheetTimeZone();
  const range = sheet.getRange(1, 1, lastRow, lastCol);
  const rawValues = range.getValues();
  const headers = rawValues[0].map(function (h) { return String(h || '').trim(); });

  // Propagate top-left values inside merged vertical ranges so continuation rows
  // carry their exact truck metadata without bleeding across separate trucks.
  const mergedRanges = range.getMergedRanges();
  for (let m = 0; m < mergedRanges.length; m++) {
    const mr = mergedRanges[m];
    const startR = mr.getRow();
    const numR = mr.getNumRows();
    const startC = mr.getColumn();
    const numC = mr.getNumColumns();
    if (startR < 2 || numR <= 1) continue;

    const topValue = rawValues[startR - 1][startC - 1];
    for (let r = startR; r < startR + numR; r++) {
      for (let c = startC; c < startC + numC; c++) {
        if (r - 1 < rawValues.length && c - 1 < rawValues[r - 1].length) {
          if (rawValues[r - 1][c - 1] === '' || rawValues[r - 1][c - 1] === null) {
            rawValues[r - 1][c - 1] = topValue;
          }
        }
      }
    }
  }

  const rows = [];
  for (let r = 1; r < rawValues.length; r++) {
    const serialized = [];
    let hasAnyData = false;
    for (let c = 0; c < rawValues[r].length; c++) {
      const cell = serializeCell_(rawValues[r][c], tz);
      if (cell !== '' && cell !== false) hasAnyData = true;
      serialized.push(cell);
    }
    if (hasAnyData) {
      rows.push({
        rowIndex: r + 1,
        values: serialized,
      });
    }
  }

  return {
    ok: true,
    sheetName: sheet.getName(),
    gid: sheet.getSheetId(),
    headers: headers,
    rows: rows,
    fetchedAt: new Date().toISOString(),
  };
}

/**
 * Finds contiguous row blocks per truck ID in the sheet using merged ranges
 * on the "NR AUTA" column plus blank-ID continuation rows with a product name.
 */
function findTruckBlocks_(sheet, colMap) {
  const lastRow = sheet.getLastRow();
  if (lastRow < 2 || !colMap.id) return [];

  const idCol = colMap.id;
  const towarCol = colMap.towar || (idCol + 3);
  const idValues = sheet.getRange(2, idCol, lastRow - 1, 1).getValues();
  const towarValues = sheet.getRange(2, towarCol, lastRow - 1, 1).getValues();

  const idMergedEnd = {};
  const idMerges = sheet.getRange(2, idCol, lastRow - 1, 1).getMergedRanges();
  for (let i = 0; i < idMerges.length; i++) {
    const mr = idMerges[i];
    idMergedEnd[mr.getRow()] = mr.getRow() + mr.getNumRows() - 1;
  }

  const blocks = [];
  let row = 2;
  while (row <= lastRow) {
    const idText = String(idValues[row - 2][0] || '').trim();
    if (!idText) {
      row++;
      continue;
    }

    let endRow = idMergedEnd[row] || row;
    while (endRow < lastRow) {
      const nextIdx = (endRow + 1) - 2;
      const nextId = String(idValues[nextIdx][0] || '').trim();
      const nextTowar = String(towarValues[nextIdx][0] || '').trim();
      if (nextId === '' && nextTowar !== '') {
        endRow++;
      } else {
        break;
      }
    }

    blocks.push({
      id: idText,
      startRow: row,
      rowCount: endRow - row + 1,
    });
    row = endRow + 1;
  }
  return blocks;
}

function parseIsoDate_(isoStr) {
  if (!isoStr) return '';
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(isoStr).trim());
  if (!match) return String(isoStr);
  return new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
}

function toNumericOrPreserved_(incoming, existingVal) {
  const str = String(incoming === null || incoming === undefined ? '' : incoming).trim();
  if (str === '') {
    const existingStr = String(existingVal || '').trim().toUpperCase();
    if (existingStr === 'X' || existingStr === 'XXX') return existingVal;
    return '';
  }
  const normalized = str.replace(',', '.');
  const num = Number(normalized);
  return isNaN(num) ? str : num;
}

function toYesNoOrPreserved_(flag, existingVal) {
  const existingStr = String(existingVal || '').trim().toUpperCase();
  if (flag) {
    if (existingStr === 'XXX' || existingStr === 'X') return existingVal;
    return 'TAK';
  }
  return '';
}

function writeTruckBlockValues_(sheet, colMap, startRow, truck, existingTopValues, shouldRemerge) {
  const goods = (Array.isArray(truck.goods) && truck.goods.length > 0)
    ? truck.goods
    : [{ towar: '', ilosc_palet: '', cena: '' }];
  const count = goods.length;

  const setCell = function (row, col, val) {
    if (!col) return;
    sheet.getRange(row, col).setValue(val);
  };

  const prev = function (col) {
    return (existingTopValues && col) ? existingTopValues[col - 1] : '';
  };

  setCell(startRow, colMap.id, truck.id || '');
  setCell(startRow, colMap.data_zaladunku, parseIsoDate_(truck.data_zaladunku));
  setCell(startRow, colMap.dostawca, truck.dostawca || '');
  setCell(startRow, colMap.firma_transportowa, truck.firma_transportowa || '');
  setCell(
    startRow,
    colMap.stawka_za_fracht_euro,
    toNumericOrPreserved_(truck.stawka_za_fracht_euro, prev(colMap.stawka_za_fracht_euro))
  );
  setCell(startRow, colMap.nr_rej_auta, truck.nr_rej_auta || '');
  setCell(startRow, colMap.fv_za_transport, truck.fv_za_transport || '');
  setCell(startRow, colMap.data_rozladunku, parseIsoDate_(truck.data_rozladunku));
  setCell(startRow, colMap.agencja_celna, truck.agencja_celna || '');
  setCell(startRow, colMap.fv_od_agencji, truck.fv_od_agencji || '');
  setCell(startRow, colMap.sad, toYesNoOrPreserved_(Boolean(truck.sad), prev(colMap.sad)));
  setCell(startRow, colMap.zc_299_291, toYesNoOrPreserved_(Boolean(truck.zc_299_291), prev(colMap.zc_299_291)));
  setCell(startRow, colMap.uwagi, truck.uwagi || '');

  for (let i = 0; i < count; i++) {
    const r = startRow + i;
    const g = goods[i] || {};
    const existingCena = colMap.cena ? sheet.getRange(r, colMap.cena).getValue() : '';
    const existingPalet = colMap.ilosc_palet ? sheet.getRange(r, colMap.ilosc_palet).getValue() : '';

    setCell(r, colMap.towar, g.towar || '');
    setCell(r, colMap.ilosc_palet, toNumericOrPreserved_(g.ilosc_palet, existingPalet));
    setCell(r, colMap.cena, toNumericOrPreserved_(g.cena, existingCena));
    setCell(r, colMap.dok, Boolean(truck.dok));
  }

  if (shouldRemerge && count > 1) {
    for (let k = 0; k < MERGEABLE_FIELD_KEYS.length; k++) {
      const col = colMap[MERGEABLE_FIELD_KEYS[k]];
      if (col) {
        const range = sheet.getRange(startRow, col, count, 1);
        range.breakApart();
        range.merge();
      }
    }
  }
}

function writeTrucksToSheet_(sheet, incomingTrucks, keepIdsList, deleteMissing) {
  const lastCol = Math.max(sheet.getLastColumn(), 1);
  const headers = sheet.getRange(1, 1, 1, lastCol).getValues()[0];
  const colMap = buildColumnMap_(headers);
  if (!colMap.id) {
    return { ok: false, error: 'Nie znaleziono kolumny "NR AUTA" w wierszu 1 arkusza.' };
  }

  const incomingById = {};
  for (let i = 0; i < incomingTrucks.length; i++) {
    const t = incomingTrucks[i];
    if (t && t.id) incomingById[String(t.id).trim()] = t;
  }

  const keepIds = {};
  if (keepIdsList) {
    for (let i = 0; i < keepIdsList.length; i++) {
      keepIds[String(keepIdsList[i]).trim()] = true;
    }
  } else {
    for (const id in incomingById) {
      keepIds[id] = true;
    }
  }

  const existingBlocks = findTruckBlocks_(sheet, colMap);
  const existingIds = {};
  for (let i = 0; i < existingBlocks.length; i++) {
    existingIds[existingBlocks[i].id] = true;
  }

  let updated = 0;
  let deleted = 0;
  let appended = 0;

  // Process existing blocks bottom-to-top so inserting/deleting rows never shifts earlier indices.
  for (let i = existingBlocks.length - 1; i >= 0; i--) {
    const block = existingBlocks[i];
    const truck = incomingById[block.id];

    if (!truck) {
      if (deleteMissing && !keepIds[block.id]) {
        sheet.getRange(block.startRow, 1, block.rowCount, lastCol).breakApart();
        sheet.deleteRows(block.startRow, block.rowCount);
        deleted++;
      }
      continue;
    }

    const desiredRows = (Array.isArray(truck.goods) && truck.goods.length > 0)
      ? truck.goods.length
      : 1;
    const existingTopValues = sheet.getRange(block.startRow, 1, 1, lastCol).getValues()[0];
    const rowCountChanged = desiredRows !== block.rowCount;

    if (rowCountChanged) {
      for (let k = 0; k < MERGEABLE_FIELD_KEYS.length; k++) {
        const col = colMap[MERGEABLE_FIELD_KEYS[k]];
        if (col) sheet.getRange(block.startRow, col, block.rowCount, 1).breakApart();
      }
      if (desiredRows > block.rowCount) {
        sheet.insertRowsAfter(block.startRow + block.rowCount - 1, desiredRows - block.rowCount);
      } else {
        sheet.deleteRows(block.startRow + desiredRows, block.rowCount - desiredRows);
      }
    }

    writeTruckBlockValues_(sheet, colMap, block.startRow, truck, existingTopValues, rowCountChanged);
    updated++;
  }

  // Append trucks that do not exist in the sheet yet.
  for (let i = 0; i < incomingTrucks.length; i++) {
    const truck = incomingTrucks[i];
    const id = truck && truck.id ? String(truck.id).trim() : '';
    if (!id || existingIds[id]) continue;

    const startRow = Math.max(sheet.getLastRow() + 1, 2);
    const desiredRows = (Array.isArray(truck.goods) && truck.goods.length > 0)
      ? truck.goods.length
      : 1;
    if (startRow + desiredRows - 1 > sheet.getMaxRows()) {
      sheet.insertRowsAfter(sheet.getMaxRows(), (startRow + desiredRows - 1) - sheet.getMaxRows());
    }
    writeTruckBlockValues_(sheet, colMap, startRow, truck, null, true);
    appended++;
  }

  return {
    ok: true,
    sheetName: sheet.getName(),
    updated: updated,
    appended: appended,
    deleted: deleted,
  };
}
