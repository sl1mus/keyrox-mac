// Keyrox TKL macOS controller — local snapshots and live device controls

(function() {
  'use strict';

  // Profile Storage State
  const defaultProfiles = {
    0: { mode: 1, dir: 0, brightness: 4, speed: 2, fgColor: { r: 255, g: 0, b: 0 }, bgColor: { r: 0, g: 102, b: 255 }, matrixColor: { r: 0, g: 255, b: 0 }, remaps: {}, matrixColors: {} },
    1: { mode: 0, dir: 0, brightness: 4, speed: 2, fgColor: { r: 0, g: 255, b: 0 }, bgColor: { r: 255, g: 0, b: 0 }, matrixColor: { r: 0, g: 255, b: 0 }, remaps: {}, matrixColors: {} },
    2: { mode: 8, dir: 0, brightness: 3, speed: 2, fgColor: { r: 0, g: 102, b: 255 }, bgColor: { r: 255, g: 255, b: 0 }, matrixColor: { r: 0, g: 255, b: 0 }, remaps: {}, matrixColors: {} },
    3: { mode: 9, dir: 0, brightness: 4, speed: 1, fgColor: { r: 255, g: 0, b: 255 }, bgColor: { r: 0, g: 255, b: 255 }, matrixColor: { r: 0, g: 255, b: 0 }, remaps: {}, matrixColors: {} }
  };

  // Legacy files retain their P1-P4 data; these are local snapshots, not device banks.
  const isRecord = value => value !== null && typeof value === 'object' && !Array.isArray(value);
  const intRange = (v, min, max) => Number.isInteger(v) && v >= min && v <= max;
  const validRGB = v => isRecord(v) && ['r', 'g', 'b'].every(k => intRange(v[k], 0, 255));
  const copyRGB = v => ({r: v.r, g: v.g, b: v.b});
  function normalizeProfiles(raw) {
    if (!isRecord(raw) || Object.keys(raw).some(k => !/^[0-3]$/.test(k))) return null;
    const result = {};
    for (let i = 0; i < 4; i++) {
      const p = Object.prototype.hasOwnProperty.call(raw, i) ? raw[i] : defaultProfiles[i];
      if (!isRecord(p) || !intRange(p.mode, 0, 19) || !intRange(p.dir, 0, 3) ||
          !intRange(p.brightness, 0, 4) || !intRange(p.speed, 0, 4) ||
          !validRGB(p.fgColor) || !validRGB(p.bgColor) || !validRGB(p.matrixColor) ||
          !isRecord(p.remaps) || !isRecord(p.matrixColors)) return null;
      const remaps = {}, matrixColors = {};
      for (const [k,v] of Object.entries(p.remaps)) {
        if (!/^(0|[1-9][0-9]*)$/.test(k) || !intRange(Number(k), 0, 86) ||
            !isRecord(v) || typeof v.type !== 'string' || typeof v.label !== 'string' ||
            v.label.length > 256 || !intRange(v.code, 0, 65535)) return null;
        remaps[k] = {type: v.type, label: v.label, code: v.code};
      }
      for (const [k,v] of Object.entries(p.matrixColors)) {
        if (!/^(0|[1-9][0-9]*)$/.test(k) || !intRange(Number(k), 0, 86) || !validRGB(v)) return null;
        matrixColors[k] = copyRGB(v);
      }
      result[i] = {mode:p.mode, dir:p.dir, brightness:p.brightness, speed:p.speed,
        fgColor:copyRGB(p.fgColor), bgColor:copyRGB(p.bgColor), matrixColor:copyRGB(p.matrixColor),
        remaps, matrixColors};
    }
    return result;
  }

  let profiles = normalizeProfiles({});
  try {
    const saved = localStorage.getItem('keyrox_profiles');
    if (saved) {
      profiles = normalizeProfiles(JSON.parse(saved)) || profiles;
    }
  } catch (e) {
    console.error('[Keyrox] Error reading profiles from localStorage', e);
  }

  // Active Runtime State
  const state = {
    connected: false,
    currentProfile: 0,
    currentMode: 1,
    currentDir: 0,
    currentBrightness: 4,
    currentSpeed: 2,
    activeLayer: 'fg', // 'fg' | 'bg'
    fgColor: { r: 255, g: 0, b: 0 },
    bgColor: { r: 0, g: 102, b: 255 },
    matrixColor: { r: 0, g: 255, b: 0 },
    selectedKeys: new Set(),
    activeRemapKey: null,
    activeRemapType: 'single',
    remaps: new Map(), // keyIdx -> { type, label, code }
    keyCustomColors: new Map() // keyIdx -> { r, g, b }
  };

  // DOM Elements
  const canvas = document.getElementById('keyboard-canvas');
  const selectedCountText = document.getElementById('keys-selected-count');
  const modeSelect = document.getElementById('mode-select');
  const sliderBrightness = document.getElementById('slider-brightness');
  const sliderSpeed = document.getElementById('slider-speed');
  const valBrightness = document.getElementById('val-brightness');
  const valSpeed = document.getElementById('val-speed');
  
  // LED Palette elements
  const btnLayerFg = document.getElementById('btn-layer-fg');
  const btnLayerBg = document.getElementById('btn-layer-bg');
  const colorPreview = document.getElementById('color-preview');
  const colorHex = document.getElementById('color-hex');
  const sliderR = document.getElementById('slider-r');
  const sliderG = document.getElementById('slider-g');
  const sliderB = document.getElementById('slider-b');
  const valR = document.getElementById('val-r');
  const valG = document.getElementById('val-g');
  const valB = document.getElementById('val-b');

  // Matrix Palette elements
  const matrixColorPreview = document.getElementById('matrix-color-preview');
  const matrixColorHex = document.getElementById('matrix-color-hex');
  const matrixSliderR = document.getElementById('matrix-slider-r');
  const matrixSliderG = document.getElementById('matrix-slider-g');
  const matrixSliderB = document.getElementById('matrix-slider-b');
  const matrixValR = document.getElementById('matrix-val-r');
  const matrixValG = document.getElementById('matrix-val-g');
  const matrixValB = document.getElementById('matrix-val-b');

  // Remap elements
  const remapKeyName = document.getElementById('remap-key-name');
  const remapKeyCode = document.getElementById('remap-key-code');
  const selectSingleKey = document.getElementById('select-single-key');
  const selectMediaKey = document.getElementById('select-media-key');
  const selectShortcutKey = document.getElementById('select-shortcut-key');
  const remapActiveList = document.getElementById('remap-active-list');

  // Status elements
  const statusDot = document.getElementById('status-dot');
  const statusText = document.getElementById('status-text');
  const infoFw = document.getElementById('info-fw-version');

  // Native Bridge Helper
  function sendToNative(payload) {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.keyrox) {
      window.webkit.messageHandlers.keyrox.postMessage(payload);
    } else {
      console.log('[NativeBridge Mock]', payload);
    }
  }

  // Track requested writes until the native transport reports a result.
  let hardwareRequestId = 0;
  const pendingHardwareRequests = new Map();
  function requestHardwareChange(payload, onAccepted) {
    const requestId = ++hardwareRequestId;
    const timeout = setTimeout(() => {
      pendingHardwareRequests.delete(requestId);
      showToast('Нет ответа: состояние устройства неизвестно');
    }, 15000);
    pendingHardwareRequests.set(requestId, { timeout, onAccepted });
    sendToNative({ ...payload, requestId });
  }
  window.onHardwareResult = function(result) {
    const pending = result && pendingHardwareRequests.get(result.requestId);
    if (!pending) return;
    clearTimeout(pending.timeout);
    pendingHardwareRequests.delete(result.requestId);
    if (result.accepted === true) pending.onAccepted();
    else showToast('Команда не завершена; возможны частичные изменения');
  };

  // Toast Helper
  function showToast(msg) {
    const toast = document.getElementById('toast-notification');
    if (toast) {
      toast.textContent = msg;
      toast.classList.add('show');
      clearTimeout(toast._timer);
      toast._timer = setTimeout(() => toast.classList.remove('show'), 2600);
    }
  }

  // 1. Render Keyboard Keys
  function renderKeyboard() {
    if (!canvas || typeof KEYROX_KEYS === 'undefined') return;
    canvas.innerHTML = '';

    KEYROX_KEYS.forEach(k => {
      const el = document.createElement('div');
      el.className = 'keycap';
      el.id = `key-${k.idx}`;
      el.dataset.idx = k.idx;
      el.dataset.name = k.name;
      el.style.left = `${k.x}px`;
      el.style.top = `${k.y}px`;
      el.style.width = `${k.w}px`;
      el.style.height = `${k.h}px`;

      // Display key name
      let displayName = k.name;
      if (displayName === 'LeftShift' || displayName === 'LeftShif') displayName = 'Shift';
      if (displayName === 'RightShift') displayName = 'Shift';
      if (displayName === 'LeftCtrl') displayName = 'Ctrl';
      if (displayName === 'RightCtrl') displayName = 'Ctrl';
      if (displayName === 'LeftWin') displayName = 'Win';
      if (displayName === 'LeftAlt' || displayName === 'LeftAtl') displayName = 'Alt';
      if (displayName === 'RightAlt') displayName = 'Alt';
      if (displayName === 'Spacebar') displayName = ' ';
      if (displayName === 'PrintScreen') displayName = 'PrtSc';
      if (displayName === 'ScrollLock') displayName = 'ScrLk';
      if (displayName === 'CapsLock') displayName = 'Caps';
      if (displayName === 'Backspace') displayName = '⌫';
      if (displayName === 'Enter') displayName = '↵';
      if (displayName === 'Insert') displayName = 'Ins';
      if (displayName === 'Home') displayName = 'Hm';
      if (displayName === 'PageUp') displayName = 'PgUp';
      if (displayName === 'PageDown') displayName = 'PgDn';
      if (displayName === 'ArrowUp') displayName = '▲';
      if (displayName === 'ArrowDown') displayName = '▼';
      if (displayName === 'ArrowLeft') displayName = '◀';
      if (displayName === 'ArrowRight') displayName = '▶';

      el.textContent = displayName;
      el.title = `${k.name} (HID: 0x${k.val.toString(16).toUpperCase()}, Индекс: ${k.idx})`;

      // Click handler
      el.addEventListener('click', () => {
        const currentActiveTab = document.querySelector('.tab-btn.active')?.dataset.tab;
        if (currentActiveTab === 'remap') {
          setActiveRemapKey(k);
          return;
        }

        if (state.selectedKeys.has(k.idx)) {
          state.selectedKeys.delete(k.idx);
          el.classList.remove('selected');
        } else {
          state.selectedKeys.add(k.idx);
          el.classList.add('selected');
        }
        updateSelectedCount();
      });

      canvas.appendChild(el);
    });

    const defaultKey = KEYROX_KEYS.find(k => k.name === 'Spacebar') || KEYROX_KEYS[0];
    if (defaultKey) setActiveRemapKey(defaultKey);

    if (selectSingleKey) {
      selectSingleKey.innerHTML = '';
      KEYROX_KEYS.forEach(k => {
        const opt = document.createElement('option');
        opt.value = k.val;
        opt.textContent = `${k.name} (0x${k.val.toString(16).toUpperCase()})`;
        selectSingleKey.appendChild(opt);
      });
    }
  }

  function setActiveRemapKey(k) {
    state.activeRemapKey = k;
    if (remapKeyName) remapKeyName.textContent = k.name;
    if (remapKeyCode) remapKeyCode.textContent = `[Индекс: ${k.idx}, HID: 0x${k.val.toString(16).toUpperCase()}]`;

    document.querySelectorAll('.keycap').forEach(el => el.classList.remove('remap-target'));
    const targetEl = document.getElementById(`key-${k.idx}`);
    if (targetEl) targetEl.classList.add('remap-target');

    if (selectSingleKey) selectSingleKey.value = k.val;
  }

  function updateSelectedCount() {
    if (selectedCountText) {
      selectedCountText.textContent = `Выбрано клавиш: ${state.selectedKeys.size}`;
    }
  }

  // 2. Selection Helpers
  function clearSelection() {
    state.selectedKeys.clear();
    document.querySelectorAll('.keycap.selected').forEach(el => el.classList.remove('selected'));
    updateSelectedCount();
  }

  function selectKeysByFilter(filterFn) {
    clearSelection();
    KEYROX_KEYS.forEach(k => {
      if (filterFn(k)) {
        state.selectedKeys.add(k.idx);
        const el = document.getElementById(`key-${k.idx}`);
        if (el) el.classList.add('selected');
      }
    });
    updateSelectedCount();
  }

  document.getElementById('btn-select-all')?.addEventListener('click', () => {
    selectKeysByFilter(() => true);
  });

  document.getElementById('btn-select-clear')?.addEventListener('click', () => {
    clearSelection();
  });

  document.getElementById('btn-select-wasd')?.addEventListener('click', () => {
    const targets = new Set(['W', 'A', 'S', 'D', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']);
    selectKeysByFilter(k => targets.has(k.name));
  });

  document.getElementById('btn-select-fkeys')?.addEventListener('click', () => {
    selectKeysByFilter(k => k.name.startsWith('F') || ['Esc', 'PrintScreen', 'ScrollLock', 'Pause'].includes(k.name));
  });

  document.getElementById('btn-select-numrow')?.addEventListener('click', () => {
    const nums = new Set(['~', '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=']);
    selectKeysByFilter(k => nums.has(k.name));
  });

  // 3. Tab Switching
  document.querySelectorAll('.tab-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
      document.querySelectorAll('.tab-panel').forEach(p => p.classList.remove('active'));

      btn.classList.add('active');
      const targetId = `tab-panel-${btn.dataset.tab}`;
      const panel = document.getElementById(targetId);
      if (panel) panel.classList.add('active');

      if (btn.dataset.tab === 'remap' && state.activeRemapKey) {
        setActiveRemapKey(state.activeRemapKey);
      }
    });
  });

  // 4. Profile Management & Persistence
  function updateProfileSummary() {
    const p = profiles[state.currentProfile];
    const summary = document.getElementById('local-profile-summary');
    if (summary) summary.textContent = 'P' + (state.currentProfile + 1) +
      ': режим ' + p.mode + ', яркость ' + p.brightness + '/4';
  }
  function saveCurrentProfile() {
    const p = state.currentProfile;
    const next = normalizeProfiles({...profiles, [p]: {
      mode: state.currentMode, dir: state.currentDir,
      brightness: state.currentBrightness, speed: state.currentSpeed,
      fgColor: state.fgColor, bgColor: state.bgColor, matrixColor: state.matrixColor,
      remaps: Object.fromEntries(state.remaps), matrixColors: Object.fromEntries(state.keyCustomColors)
    }});
    if (!next) { showToast('Не удалось сохранить: некорректные данные'); return; }
    profiles = next;
    updateProfileSummary();
    sendToNative({ action: 'saveProfileToFile', data: profiles });
  }
  window.onProfileSaved = function(result) {
    if (result?.saved === true) {
      try { localStorage.setItem('keyrox_profiles', JSON.stringify(profiles)); } catch (e) { console.error(e); }
      showToast('Локальные профили сохранены на диск');
    } else showToast('Ошибка записи профилей на диск');
  };
  function loadProfile(p) {
    if (!intRange(p, 0, 3)) return;
    state.currentProfile = p;
    document.querySelectorAll('.profile-btn').forEach(btn =>
      btn.classList.toggle('active', Number(btn.dataset.profile) === p));
    updateProfileSummary();
    showToast('Выбран локальный профиль P' + (p + 1) + '; клавиатура не изменена');
  }
  function applyProfileLighting() {
    const p = profiles[state.currentProfile];
    if (![0,1,3,5,7,8,9,11,12,13,14,16].includes(p.mode) ||
        ([7,14].includes(p.mode) && p.dir < 2)) {
      showToast('Режим или направление не поддерживается для применения профиля');
      return;
    }
    const selected = state.currentProfile;
    requestHardwareChange({action:'applyLightingProfile', mode:p.mode, dir:p.dir, brightness:p.brightness,
      speed:p.speed, ...p.fgColor, bg_r:p.bgColor.r, bg_g:p.bgColor.g, bg_b:p.bgColor.b}, () => {
      if (state.currentProfile === selected) {
        if ([0,3,5,9,11,12,13,16].includes(p.mode)) {
          state.fgColor = copyRGB(p.fgColor); state.bgColor = copyRGB(p.bgColor);
          updatePaletteUI();
        }
        if ([1,7,14].includes(p.mode)) {
          state.currentDir = p.dir;
          document.querySelectorAll('.dir-btn').forEach(btn =>
            btn.classList.toggle('active', Number(btn.dataset.dir) === p.dir));
        }
      }
      showToast('Подсветка применена; команда сохранения Flash не отправлялась');
    });
  }
  document.querySelectorAll('.profile-btn').forEach(btn => {
    btn.addEventListener('click', () => loadProfile(Number(btn.dataset.profile)));
  });
  document.getElementById('btn-save-current-profile')?.addEventListener('click', saveCurrentProfile);
  document.getElementById('btn-apply-local-profile')?.addEventListener('click', applyProfileLighting);

  document.getElementById('btn-load-current-profile')?.addEventListener('click', () => {
    loadHardwareAndProfileSettings();
  });

  document.getElementById('btn-reload-hardware-settings')?.addEventListener('click', () => {
    loadHardwareAndProfileSettings();
  });

  document.getElementById('btn-status-revive')?.addEventListener('click', () => {
    showToast('⚡ Отправка USB Bus Reset в контроллер...');
    sendToNative({ action: 'reviveDevice' });
  });

  // 5. Lighting Mode & Direction Controls
  modeSelect?.addEventListener('change', () => {
    const mode = parseInt(modeSelect.value, 10);
    state.currentMode = mode;
    sendToNative({ action: 'setMode', mode: mode, dir: state.currentDir });
  });

  document.querySelectorAll('.dir-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      document.querySelectorAll('.dir-btn').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      const dir = parseInt(btn.dataset.dir, 10);
      state.currentDir = dir;
      sendToNative({ action: 'setDirection', dir });
    });
  });

  sliderBrightness?.addEventListener('input', () => {
    const val = parseInt(sliderBrightness.value, 10);
    state.currentBrightness = val;
    if (valBrightness) valBrightness.textContent = `${val} / 4`;
  });
  sliderBrightness?.addEventListener('change', () => {
    sendToNative({ action: 'setBrightness', value: Number(sliderBrightness.value) });
  });

  sliderSpeed?.addEventListener('input', () => {
    const val = parseInt(sliderSpeed.value, 10);
    state.currentSpeed = val;
    if (valSpeed) valSpeed.textContent = `${val} / 4`;
  });
  sliderSpeed?.addEventListener('change', () => {
    sendToNative({ action: 'setSpeed', value: Number(sliderSpeed.value) });
  });

  document.getElementById('btn-led-off')?.addEventListener('click', () => {
    sendToNative({ action: 'turnOff' });
  });

  document.getElementById('btn-led-on')?.addEventListener('click', () => {
    sendToNative({ action: 'turnOn' });
  });

  // 6. Dual Color Palette (Foreground / Background)
  function rgbToHex(r, g, b) {
    return '#' + [r, g, b].map(x => {
      const hex = x.toString(16);
      return hex.length === 1 ? '0' + hex : hex;
    }).join('').toUpperCase();
  }

  function hexToRgb(hex) {
    const bigint = parseInt(hex.replace('#', ''), 16);
    return {
      r: (bigint >> 16) & 255,
      g: (bigint >> 8) & 255,
      b: bigint & 255
    };
  }

  function updatePaletteUI() {
    const col = state.activeLayer === 'fg' ? state.fgColor : state.bgColor;
    if (colorPreview) colorPreview.style.background = `rgb(${col.r}, ${col.g}, ${col.b})`;
    if (colorHex) colorHex.textContent = rgbToHex(col.r, col.g, col.b);
    if (sliderR) sliderR.value = col.r;
    if (sliderG) sliderG.value = col.g;
    if (sliderB) sliderB.value = col.b;
    if (valR) valR.textContent = col.r;
    if (valG) valG.textContent = col.g;
    if (valB) valB.textContent = col.b;
  }

  btnLayerFg?.addEventListener('click', () => {
    btnLayerFg.classList.add('active');
    btnLayerBg?.classList.remove('active');
    state.activeLayer = 'fg';
    updatePaletteUI();
  });

  btnLayerBg?.addEventListener('click', () => {
    btnLayerBg.classList.add('active');
    btnLayerFg?.classList.remove('active');
    state.activeLayer = 'bg';
    updatePaletteUI();
  });

  function onRgbSliderChange() {
    const r = parseInt(sliderR.value, 10);
    const g = parseInt(sliderG.value, 10);
    const b = parseInt(sliderB.value, 10);
    if (state.activeLayer === 'fg') {
      state.fgColor = { r, g, b };
    } else {
      state.bgColor = { r, g, b };
    }
    updatePaletteUI();
  }

  function applyCurrentColor(mode = state.currentMode) {
    if (![0, 3, 5, 9, 11, 12, 13, 16].includes(mode)) return;
    sendToNative({
      action: 'setColor',
      mode,
      r: state.fgColor.r,
      g: state.fgColor.g,
      b: state.fgColor.b,
      bg_r: state.bgColor.r,
      bg_g: state.bgColor.g,
      bg_b: state.bgColor.b
    });
  }

  sliderR?.addEventListener('input', onRgbSliderChange);
  sliderG?.addEventListener('input', onRgbSliderChange);
  sliderB?.addEventListener('input', onRgbSliderChange);

  [sliderR, sliderG, sliderB].forEach(slider => {
    slider?.addEventListener('change', () => applyCurrentColor());
  });

  document.querySelectorAll('#tab-panel-led .palette-swatches .swatch').forEach(sw => {
    sw.addEventListener('click', () => {
      const rgb = hexToRgb(sw.dataset.color);
      if (state.activeLayer === 'fg') {
        state.fgColor = rgb;
      } else {
        state.bgColor = rgb;
      }
      updatePaletteUI();
      applyCurrentColor();
    });
  });

  document.getElementById('btn-apply-all-color')?.addEventListener('click', () => {
    const color = state.activeLayer === 'fg' ? state.fgColor : state.bgColor;
    sendToNative({ action: 'setColor', ...color });
  });

  document.getElementById('btn-apply-selected-color')?.addEventListener('click', () => {
    if (state.selectedKeys.size === 0) {
      alert('Пожалуйста, выделите хотя бы одну клавишу на клавиатуре.');
      return;
    }
    const color = state.activeLayer === 'fg' ? state.fgColor : state.bgColor;
    applyMatrixColors(state.selectedKeys, color);
  });

  document.getElementById('btn-save-flash')?.addEventListener('click', () => {
    if (confirm('Отправить команду сохранения текущих настроек клавиатуры во Flash?'))
      requestHardwareChange({action:'saveSettings'}, () => showToast('Команда сохранения отправлена; сохранение не проверено'));
  });

  // 7. Key Remap Logic
  document.querySelectorAll('.remap-type-btn').forEach(btn => {
    btn.addEventListener('click', () => {
      document.querySelectorAll('.remap-type-btn').forEach(b => b.classList.remove('active'));
      document.querySelectorAll('.remap-subpanel').forEach(p => p.classList.remove('active'));

      btn.classList.add('active');
      state.activeRemapType = btn.dataset.type;
      const subpanel = document.getElementById(`subpanel-${btn.dataset.type}`);
      if (subpanel) subpanel.classList.add('active');
    });
  });

  document.getElementById('btn-apply-remap')?.addEventListener('click', () => {
    if (!state.activeRemapKey) return;
    const k = state.activeRemapKey;
    let targetCode = 0;
    let label = '';

    if (state.activeRemapType === 'single') {
      targetCode = parseInt(selectSingleKey.value, 10);
      const opt = selectSingleKey.options[selectSingleKey.selectedIndex];
      label = opt ? opt.textContent : `Key 0x${targetCode.toString(16)}`;
    } else if (state.activeRemapType === 'media') {
      targetCode = parseInt(selectMediaKey.value, 16);
      const opt = selectMediaKey.options[selectMediaKey.selectedIndex];
      label = opt ? opt.textContent : `Media 0x${targetCode.toString(16)}`;
    } else if (state.activeRemapType === 'shortcut') {
      label = selectShortcutKey.options[selectShortcutKey.selectedIndex].textContent;
      targetCode = 0x8000;
    } else if (state.activeRemapType === 'macro') {
      label = 'Custom Macro';
      targetCode = 0x9000;
    } else if (state.activeRemapType === 'disable') {
      targetCode = 0x0000;
      label = 'Отключена (Disabled)';
    }

    const remap = { type: state.activeRemapType, label, code: targetCode };
    requestHardwareChange({ action: 'setKeyRemap', keyIndex: k.idx, targetCode }, () => {
      state.remaps.set(k.idx, remap);
      updateRemapList();
      showToast('Команда переназначения отправлена');
    });
  });

  document.getElementById('btn-reset-key')?.addEventListener('click', () => {
    if (!state.activeRemapKey) return;
    const k = state.activeRemapKey;
    requestHardwareChange({ action: 'setKeyRemap', keyIndex: k.idx, targetCode: k.val }, () => {
      state.remaps.delete(k.idx);
      updateRemapList();
      showToast('Команда сброса клавиши отправлена');
    });
  });

  document.getElementById('btn-reset-all-remaps')?.addEventListener('click', () => {
    if (confirm('Сбросить текущие переназначения клавиатуры?')) {
      requestHardwareChange({ action: 'resetRemap' }, () => {
        state.remaps.clear();
        updateRemapList();
        showToast('Команда сброса переназначений отправлена');
      });
    }
  });

  document.getElementById('btn-reset-macros')?.addEventListener('click', () => {
    if (confirm('Очистить все сохраненные макросы?')) {
      requestHardwareChange({ action: 'resetMacro' }, () => showToast('Команда очистки макросов отправлена'));
    }
  });

  document.getElementById('btn-save-remap-flash')?.addEventListener('click', () => {
    if (confirm('Отправить команду сохранения текущих настроек клавиатуры во Flash?'))
      requestHardwareChange({action:'saveSettings'}, () => showToast('Команда сохранения отправлена; сохранение не проверено'));
  });

  function updateRemapList() {
    if (!remapActiveList) return;
    if (state.remaps.size === 0) {
      remapActiveList.innerHTML = '<div class="remap-empty-state">Нет переназначенных клавиш в текущем профиле. Все клавиши работают по умолчанию.</div>';
      return;
    }

    remapActiveList.innerHTML = '';
    state.remaps.forEach((remap, keyIdx) => {
      const keyInfo = KEYROX_KEYS.find(k => k.idx === keyIdx);
      const row = document.createElement('div');
      row.className = 'remap-item-row';
      row.style.cssText = 'display:flex; justify-content:space-between; padding:3px 0; border-bottom:1px solid #23262f; font-size:11px;';
      const keyLabel = document.createElement('span');
      keyLabel.style.cssText = 'color:#e79b40; font-weight:600;';
      keyLabel.textContent = keyInfo ? keyInfo.name : 'Key ' + keyIdx;
      const arrow = document.createElement('span');
      arrow.textContent = '→';
      const targetLabel = document.createElement('span');
      targetLabel.style.cssText = 'color:#ffffff;';
      targetLabel.textContent = typeof remap?.label === 'string' ? remap.label : '';
      row.appendChild(keyLabel);
      row.appendChild(arrow);
      row.appendChild(targetLabel);
      remapActiveList.appendChild(row);
    });
  }

  // 8. Custom Matrix Palette & Painting
  function updateMatrixPaletteUI() {
    const col = state.matrixColor;
    if (matrixColorPreview) matrixColorPreview.style.background = `rgb(${col.r}, ${col.g}, ${col.b})`;
    if (matrixColorHex) matrixColorHex.textContent = rgbToHex(col.r, col.g, col.b);
    if (matrixSliderR) matrixSliderR.value = col.r;
    if (matrixSliderG) matrixSliderG.value = col.g;
    if (matrixSliderB) matrixSliderB.value = col.b;
    if (matrixValR) matrixValR.textContent = col.r;
    if (matrixValG) matrixValG.textContent = col.g;
    if (matrixValB) matrixValB.textContent = col.b;
  }

  function onMatrixRgbSliderChange() {
    const r = parseInt(matrixSliderR.value, 10);
    const g = parseInt(matrixSliderG.value, 10);
    const b = parseInt(matrixSliderB.value, 10);
    state.matrixColor = { r, g, b };
    updateMatrixPaletteUI();
  }

  matrixSliderR?.addEventListener('input', onMatrixRgbSliderChange);
  matrixSliderG?.addEventListener('input', onMatrixRgbSliderChange);
  matrixSliderB?.addEventListener('input', onMatrixRgbSliderChange);

  document.querySelectorAll('#tab-panel-custom .palette-swatches .swatch').forEach(sw => {
    sw.addEventListener('click', () => {
      state.matrixColor = hexToRgb(sw.dataset.color);
      updateMatrixPaletteUI();
    });
  });

  function applyMatrixColors(keys, color) {
    for (const idx of keys) {
      if (color) state.keyCustomColors.set(idx, { ...color });
      else state.keyCustomColors.delete(idx);
      const el = document.getElementById("key-" + idx);
      if (el) el.style.backgroundColor = color ? "rgb(" + [color.r, color.g, color.b].join(",") + ")" : "";
    }
    const colors = new Array(KEYROX_KEYS.length);
    KEYROX_KEYS.forEach(({ idx }) => {
      colors[idx] = state.keyCustomColors.get(idx) || { r: 0, g: 0, b: 0 };
    });
    sendToNative({ action: 'setMatrix', colors });
  }

  document.getElementById('btn-matrix-apply')?.addEventListener('click', () => {
    if (state.selectedKeys.size === 0) {
      alert('Пожалуйста, выделите хотя бы одну клавишу на клавиатуре.');
      return;
    }
    applyMatrixColors(state.selectedKeys, state.matrixColor);
  });

  document.getElementById('btn-matrix-all')?.addEventListener('click', () => {
    applyMatrixColors(KEYROX_KEYS.map(key => key.idx), state.matrixColor);
  });

  document.getElementById('btn-matrix-clear-sel')?.addEventListener('click', () => {
    if (state.selectedKeys.size > 0) applyMatrixColors(state.selectedKeys, null);
  });

  document.getElementById('btn-matrix-clear-all')?.addEventListener('click', () => {
    applyMatrixColors(KEYROX_KEYS.map(key => key.idx), null);
  });

  document.getElementById('btn-matrix-save')?.addEventListener('click', () => {
    if (confirm('Отправить команду сохранения текущих настроек клавиатуры во Flash?'))
      requestHardwareChange({action:'saveSettings'}, () => showToast('Команда сохранения отправлена; сохранение не проверено'));
  });

  // 9. Settings Tab Controls
  document.getElementById('btn-restore-defaults')?.addEventListener('click', () => {
    if (confirm('Сбросить все настройки клавиатуры до заводских по умолчанию?')) {
      requestHardwareChange({ action: 'restoreDefaults' }, () => {
        state.keyCustomColors.clear();
        document.querySelectorAll('.keycap').forEach(el => el.style.backgroundColor = '');
        clearSelection();
        state.remaps.clear();
        updateRemapList();
        showToast('Команды восстановления отправлены; сохранение не проверено');
      });
    }
  });

  document.getElementById('btn-reset-led')?.addEventListener('click', () => {
    requestHardwareChange({ action: 'resetLed' }, () => showToast('Команды сброса подсветки отправлены'));
  });

  document.getElementById('btn-reset-led-custom')?.addEventListener('click', () => {
    requestHardwareChange({ action: 'resetLedCustom' }, () => {
      state.keyCustomColors.clear();
      document.querySelectorAll('.keycap').forEach(el => el.style.backgroundColor = '');
      showToast('Команды сброса подсветки отправлены');
    });
  });

  document.getElementById('btn-reset-macro-settings')?.addEventListener('click', () => {
    requestHardwareChange({ action: 'resetMacro' }, () => showToast('Команда очистки макросов отправлена'));
  });

  // Backup & File Export/Import
  document.getElementById('btn-export-profiles')?.addEventListener('click', () => {
    sendToNative({
      action: 'exportProfilesToFile',
      data: profiles
    });
  });

  document.getElementById('btn-import-profiles')?.addEventListener('click', () => {
    sendToNative({ action: 'importProfilesFromFile' });
  });

  document.getElementById('btn-reveal-finder')?.addEventListener('click', () => {
    sendToNative({ action: 'revealProfilesInFinder' });
  });

  // App Info & Updates
  document.getElementById('btn-check-updates-ui')?.addEventListener('click', () => {
    sendToNative({ action: 'checkForUpdates' });
  });

  document.getElementById('btn-open-github-ui')?.addEventListener('click', () => {
    sendToNative({ action: 'openUrl', url: 'https://github.com/sl1mus/keyrox-mac' });
  });

  document.getElementById('btn-show-about-ui')?.addEventListener('click', () => {
    sendToNative({ action: 'showAbout' });
  });

  // Watchdog Background Daemon Toggle
  let watchdogInstalled = false;
  let watchdogRunning = false;
  let watchdogStateKnown = false;
  let watchdogActionPending = false;

  document.getElementById('btn-toggle-watchdog')?.addEventListener('click', () => {
    if (watchdogActionPending) return;
    if (!watchdogStateKnown) {
      showToast('Повторная проверка состояния службы...');
      sendToNative({ action: 'getWatchdogStatus' });
      return;
    }
    watchdogActionPending = true;
    if (watchdogInstalled || watchdogRunning) {
      showToast('Остановка и удаление фоновой службы...');
      sendToNative({ action: 'uninstallWatchdog' });
    } else {
      showToast('Установка системного фонового Watchdog (24/7)...');
      sendToNative({ action: 'installWatchdog' });
    }
  });

  // 10. Window Minimize, Maximize & Close
  document.getElementById('btn-minimize')?.addEventListener('click', () => {
    sendToNative({ action: 'minimizeWindow' });
  });

  document.getElementById('btn-maximize')?.addEventListener('click', () => {
    sendToNative({ action: 'maximizeWindow' });
  });

  document.getElementById('btn-close')?.addEventListener('click', () => {
    sendToNative({ action: 'closeWindow' });
  });

  // 11. Native Callbacks & Hardware Sync
  let userRequestedReload = false;

  function loadHardwareAndProfileSettings() {
    userRequestedReload = true;
    showToast('Считывание настроек с клавиатуры...');
    sendToNative({ action: 'getStatus' });
  }

  window.onDeviceStatus = function(status) {
    if (!status || !status.connected) {
      state.connected = false;
      if (statusDot) statusDot.className = 'status-dot';
      if (statusText) statusText.textContent = 'Нет подтверждённого устройства — подключите одну Keyrox TKL';
      return;
    }

    state.connected = true;
    if (statusDot) statusDot.className = 'status-dot connected';
    if (statusText) {
      statusText.textContent = `Подключено — Red Square Keyrox TKL (FW: ${status.fw || 'неизвестно'})`;
    }
    if (infoFw) {
      const fw = typeof status.fw === 'string' && status.fw ? status.fw : 'неизвестно';
      infoFw.textContent = fw.replace(/PID2511-104K_/, '');
      infoFw.title = fw;
    }

    document.querySelectorAll('.dir-btn').forEach(btn => {
      const verticalOnly = [7, 14].includes(status.mode);
      btn.disabled = status.mode !== 1 && (!verticalOnly || Number(btn.dataset.dir) < 2);
    });
    if (sliderSpeed) sliderSpeed.disabled = [0, 4].includes(status.mode);
    if (sliderBrightness) sliderBrightness.disabled = status.mode === 4;

    if (userRequestedReload) {
      showToast('Считаны режим, яркость и скорость; профили на диске не являются состоянием клавиатуры');
      userRequestedReload = false;
    }

    // 2. Periodic poll: update hardware values only if not currently focused by user
    if (status.mode !== undefined && status.mode !== state.currentMode) {
      state.currentMode = status.mode;
      if (modeSelect) modeSelect.value = status.mode.toString();
    }
    if (status.brightness !== undefined && status.brightness !== state.currentBrightness && document.activeElement !== sliderBrightness) {
      state.currentBrightness = status.brightness;
      if (sliderBrightness) sliderBrightness.value = status.brightness;
      if (valBrightness) valBrightness.textContent = `${status.brightness} / 4`;
    }
    if (status.speed !== undefined && status.speed !== state.currentSpeed && document.activeElement !== sliderSpeed) {
      state.currentSpeed = status.speed;
      if (sliderSpeed) sliderSpeed.value = status.speed;
      if (valSpeed) valSpeed.textContent = `${status.speed} / 4`;
    }
  };

  window.onProfilesLoaded = function(loaded) {
    const normalized = normalizeProfiles(loaded);
    if (!normalized) { showToast('Файл профилей отклонён: неверная структура'); return; }
    profiles = normalized;
    updateProfileSummary();
    showToast('Локальные профили загружены; клавиатура не изменена');
  };

  window.onToastMessage = function(data) {
    if (data && data.message) {
      showToast(data.message);
    }
  };

  window.onWatchdogStatus = function(status) {
    if (!status) return;
    watchdogActionPending = false;
    watchdogStateKnown = status.known === true;
    watchdogInstalled = !!status.installed;
    watchdogRunning = !!status.running;

    const badge = document.getElementById('watchdog-state-badge');
    const btnText = document.getElementById('btn-toggle-watchdog-text');
    const infoWatchdog = document.getElementById('info-watchdog');

    if (!watchdogStateKnown) {
      if (badge) { badge.textContent = 'Состояние неизвестно'; badge.className = 'info-val code text-orange'; }
      if (infoWatchdog) { infoWatchdog.textContent = 'Не подтверждено'; infoWatchdog.className = 'info-val code text-orange'; }
      if (btnText) btnText.textContent = 'Повторить проверку состояния';
      return;
    }
    if (status.running) {
      if (badge) {
        badge.textContent = status.pid ? `PID ${status.pid} (24/7)` : 'Служба активна (24/7)';
        badge.className = 'info-val code text-green';
      }
      if (btnText) btnText.textContent = '⏹️ Отключить фоновую автозащиту';
      if (infoWatchdog) {
        infoWatchdog.textContent = 'In-App + Daemon (24/7)';
        infoWatchdog.className = 'info-val status-active';
      }
    } else if (status.installed) {
      if (badge) { badge.textContent = 'Установлен, не запущен'; badge.className = 'info-val code text-orange'; }
      if (btnText) btnText.textContent = 'Удалить фоновую службу';
      if (infoWatchdog) { infoWatchdog.textContent = 'Не запущен'; infoWatchdog.className = 'info-val code text-orange'; }
    } else {
      if (badge) {
        badge.textContent = 'Только пока открыто окно';
        badge.className = 'info-val code text-orange';
      }
      if (btnText) btnText.textContent = '🛡️ Включить автозащиту в фоне (24/7)';
      if (infoWatchdog) {
        infoWatchdog.textContent = 'Активен (In-App)';
        infoWatchdog.className = 'info-val status-active';
      }
    }
  };

  // Initialize
  renderKeyboard();
  updatePaletteUI();
  updateMatrixPaletteUI();
  updateSelectedCount();

  updateProfileSummary();
  // Try to load profiles from disk and hardware status
  sendToNative({ action: 'loadProfilesFromFile' });
  sendToNative({ action: 'getStatus' });
  sendToNative({ action: 'getWatchdogStatus' });

})();
