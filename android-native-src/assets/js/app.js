/* 滤芯助手 —— React + Ant Design 界面
   与原生 NFC 桥（window.AndroidNfc / window.__nfcEvent）通信。 */
/* global React, ReactDOM, antd */
(function () {
  'use strict';

  var h = React.createElement;
  var useState = React.useState;
  var useEffect = React.useEffect;
  var A = antd;
  var REPO_URL = 'https://github.com/histion/Xiaomi-air-purifier-nfc-clean';
  var APP_VERSION = 'V1.0';
  var DEFAULT_FULL_SCALE = 8000000;

  // ---------------- 内联 SVG 图标 ----------------
  var ICONS = {
    nfc: h('svg', { viewBox: '0 0 24 24', width: 20, height: 20, fill: 'none',
      stroke: 'currentColor', strokeWidth: 1.7, strokeLinecap: 'round' },
      h('path', { d: 'M13.2 7.8a6.2 6.2 0 0 1 0 8.4' }),
      h('path', { d: 'M16.4 5.2a10 10 0 0 1 0 13.6' }),
      h('path', { d: 'M10 10.2a2.8 2.8 0 0 1 0 3.6' }),
      h('circle', { cx: '6.4', cy: '12', r: '1.15', fill: 'currentColor', stroke: 'none' })),
    search: h('svg', { viewBox: '0 0 24 24', width: 16, height: 16, fill: 'none',
      stroke: 'currentColor', strokeWidth: 1.8, strokeLinecap: 'round' },
      h('circle', { cx: '11', cy: '11', r: '6.5' }),
      h('path', { d: 'M16 16l4.5 4.5' })),
    reset: h('svg', { viewBox: '0 0 24 24', width: 16, height: 16, fill: 'none',
      stroke: 'currentColor', strokeWidth: 1.8, strokeLinecap: 'round', strokeLinejoin: 'round' },
      h('path', { d: 'M4 5v5h5' }),
      h('path', { d: 'M4.6 10A8 8 0 1 1 4 14' })),
    ok: h('svg', { viewBox: '0 0 24 24', width: 18, height: 18, fill: 'none',
      stroke: 'currentColor', strokeWidth: 2, strokeLinecap: 'round', strokeLinejoin: 'round' },
      h('path', { d: 'M5 12.5l4.5 4.5L19 7.5' })),
    bad: h('svg', { viewBox: '0 0 24 24', width: 18, height: 18, fill: 'none',
      stroke: 'currentColor', strokeWidth: 2, strokeLinecap: 'round' },
      h('path', { d: 'M6.5 6.5l11 11' }),
      h('path', { d: 'M17.5 6.5l-11 11' })),
    warn: h('svg', { viewBox: '0 0 24 24', width: 18, height: 18, fill: 'none',
      stroke: 'currentColor', strokeWidth: 1.8, strokeLinecap: 'round', strokeLinejoin: 'round' },
      h('path', { d: 'M12 4.5L21 19.5H3z' }),
      h('path', { d: 'M12 10.2v4' }),
      h('circle', { cx: '12', cy: '16.8', r: '0.9', fill: 'currentColor', stroke: 'none' })),
    github: h('svg', { viewBox: '0 0 16 16', width: 16, height: 16, fill: 'currentColor' },
      h('path', { d: 'M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8z' }))
  };

  // ---------------- 适配机型数据 ----------------
  var COMPAT = [
    { name: '米家空气净化器 2 / 2S', code: 'AP11' },
    { name: '米家空气净化器 Pro / Pro H', code: 'AP11' },
    { name: '米家空气净化器 3 / 3H / 3C', code: 'JDA0' },
    { name: '米家空气净化器 4 / 4 Lite / 4 Pro', code: 'JD26' },
    { name: '除醛版 / 增强版等同代滤芯', code: '同代方案' }
  ];

  // ---------------- 桥接事件 ----------------
  function setupBridge(handlers) {
    window.__nfcEvent = function (payload) {
      try { handlers(payload.event, payload.data || {}); } catch (e) { /* 忽略渲染期异常 */ }
    };
  }

  function bridgeReady() {
    return typeof window.AndroidNfc !== 'undefined' && window.AndroidNfc !== null;
  }

  // ---------------- 小组件 ----------------
  function KvRow(props) {
    return h('div', { className: 'kv' },
      h('span', { className: 'k' }, props.k),
      h('span', { className: 'v' + (props.mono ? ' mono' : '') }, props.v));
  }

  function DialogHead(props) {
    return h('div', { className: 'dialog-head' },
      h('span', { className: 'dialog-icon ' + props.tone }, props.icon),
      h('span', { className: 'dialog-title' }, props.title));
  }

  // ---------------- 主应用 ----------------
  function App() {
    var phaseState = useState('idle'); // idle | scanning
    var phase = phaseState[0], setPhase = phaseState[1];
    var nfcState = useState(null);     // null 未知 / true 可用 / false 不可用
    var nfcOk = nfcState[0], setNfcOk = nfcState[1];
    var resultState = useState(null);
    var result = resultState[0], setResult = resultState[1];
    var errorState = useState(null);
    var error = errorState[0], setError = errorState[1];
    var fsState = useState(DEFAULT_FULL_SCALE);
    var fullScale = fsState[0], setFullScale = fsState[1];
    var tagDialogState = useState(null); // null | {ok:boolean, message:string}
    var tagDialog = tagDialogState[0], setTagDialog = tagDialogState[1];
    var confirmState = useState(false);
    var confirmOpen = confirmState[0], setConfirmOpen = confirmState[1];

    useEffect(function () {
      setupBridge(function (event, data) {
        if (event === 'tag') {
          if (data.supported) {
            setTagDialog({ ok: true, message: '该滤芯兼容本工具，可直接读取寿命或执行重置。' });
          } else {
            setTagDialog({ ok: false, message: '密码认证失败：这不是采用小米方案（NTAG213）的滤芯标签。未写入任何数据，芯片不受影响。' });
            setPhase('idle');
          }
        } else if (event === 'read') {
          setResult(data);
          setPhase('idle');
          setError(null);
        } else if (event === 'reset') {
          setResult(Object.assign({}, data, { counter: 0, isReset: true }));
          setPhase('idle');
          setError(null);
        } else if (event === 'error') {
          setError(data.message || '操作失败');
          setPhase('idle');
        }
      });
      if (bridgeReady()) {
        setNfcOk(window.AndroidNfc.isNfcSupported() && window.AndroidNfc.isNfcEnabled());
      } else {
        setNfcOk(false);
      }
    }, []);

    function scan(mode) {
      if (phase === 'scanning') return;
      if (!bridgeReady()) { setError('NFC 桥接不可用'); return; }
      setError(null);
      setPhase('scanning');
      window.AndroidNfc.startScan(mode);
    }

    function askReset() { setConfirmOpen(true); }

    var percent = null;
    if (result) {
      if (result.counter === 0) percent = 100;
      else percent = Math.round(Math.min(100, Math.max(0, 100 * (1 - result.counter / fullScale))) * 10) / 10;
    }

    // 页头
    var header = h('header', { className: 'page-header' },
      h('div', null,
        h('h1', { className: 'app-title' }, '滤芯助手'),
        h('p', { className: 'app-subtitle' }, '小米空气净化器 · NFC 滤芯计数读取与重置')),
      h('span', { className: 'version' }, APP_VERSION));

    // NFC 状态提示
    var nfcAlert = (nfcOk === false)
      ? h(A.Alert, { type: 'warning', showIcon: true, message: '本机不支持 NFC 或 NFC 已关闭，请在系统设置中检查' })
      : null;

    // 扫描卡
    var scanCard = h('section', { className: 'card' },
      h('div', { className: 'scan-status' },
        h('span', { className: 'nfc-icon' + (nfcOk === false ? ' off' : '') }, ICONS.nfc),
        h('div', { className: 'scan-copy' },
          h('p', { className: 'status-title' },
            phase === 'scanning' ? '请将手机贴近滤芯标签…' : (nfcOk === false ? 'NFC 不可用' : '将手机贴近滤芯 NFC 标签')),
          h('p', { className: 'status-sub' },
            phase === 'scanning' ? '识别到芯片后会自动弹出结果，请勿移开手机'
              : '识别到芯片后会自动弹窗提示是否支持清零'))),
      h(A.Button, {
        block: true, type: 'primary', size: 'large', icon: ICONS.search,
        loading: phase === 'scanning', disabled: nfcOk === false,
        onClick: function () { scan('read'); }
      }, '读取滤芯寿命'));

    // 错误条
    var errorAlert = error
      ? h(A.Alert, { type: 'error', showIcon: true, message: error })
      : null;

    // 结果卡
    var resultCard = null;
    if (result) {
      var resetNote = result.isReset
        ? h(A.Alert, { type: 'success', showIcon: true, style: { marginBottom: 10 },
            message: '重置成功：计数 ' + result.before + ' → 0，寿命恢复 100%。请将滤芯装回净化器（未刷新可断电重启一次）。' })
        : null;
      resultCard = h('section', { className: 'card' },
        h('div', { className: 'result-head' },
          h('h2', { className: 'section-title' }, '滤芯信息'),
          h(A.Tag, null, result.productCode || '未知')),
        resetNote,
        h(KvRow, { k: '标签 UID', v: result.uid, mono: true }),
        h(KvRow, { k: '使用计数', v: String(result.counter) + (result.counter === 0 ? '（全新 / 已重置）' : '（已使用）') }),
        h('div', { className: 'est' },
          h('div', { className: 'est-head' },
            h('span', { className: 'est-label' }, '剩余寿命估算'),
            h('span', { className: 'fullscale' },
              '满刻度 ',
              h(A.InputNumber, {
                size: 'small', min: 1, step: 100000, value: fullScale,
                onChange: function (v) { if (v && v > 0) setFullScale(v); },
                style: { width: 110 }
              }))),
          h(A.Progress, {
            percent: percent === null ? 0 : percent,
            showInfo: true, strokeWidth: 8,
            strokeColor: '#12a594', trailColor: 'var(--sage-4)'
          }),
          h('p', { className: 'note' },
            '芯片仅保存累计使用计数，满刻度值存于净化器内部、随型号而异，此为估算值；重置功能不受该参数影响。')),
        h(A.Button, {
          block: true, size: 'large', danger: true, ghost: true, icon: ICONS.reset,
          disabled: phase === 'scanning', onClick: askReset
        }, '手动重置滤芯（计数清零 → 100%）'));
    }

    // 原始数据卡
    var rawCard = (result && !result.isReset)
      ? h('section', { className: 'card' },
          h('h2', { className: 'section-title' }, '原始芯片数据'),
          h('pre', { className: 'raw' },
            '第4页 出厂编号  ' + result.p4 + '\n' +
            '第5页 产品编号  ' + result.p5 + '\n' +
            '第6页 出厂时间  ' + result.p6 + '\n' +
            '第7页 序列号    ' + result.p7 + '\n' +
            '第8页 使用计数  ' + result.p8))
      : null;

    // 适配机型卡
    var compatCard = h('section', { className: 'card' },
      h('h2', { className: 'section-title' }, '适配机型与新品'),
      h('p', { className: 'section-sub' }, '按滤芯 NFC 芯片协议适配（NTAG213 + UID 派生密码），而非按机型硬编码：'),
      h('div', { className: 'compat-list' }, COMPAT.map(function (row) {
        return h('div', { className: 'compat-row', key: row.name },
          h('span', null, row.name),
          h(A.Tag, null, row.code));
      })),
      h('p', { className: 'compat-note' },
        '新品滤芯只要沿用同一芯片方案即自动兼容，无需更新本应用；贴近滤芯后认证失败即说明不兼容（App 绝不向不兼容芯片写入任何数据）。'));

    // 免责声明
    var disclaimer = h('p', { className: 'note', style: { margin: '0 2px' } },
      '重置只清零 NFC 芯片里的使用计数，不会恢复滤芯的实际过滤能力；HEPA 滤芯物理饱和后仍应清洗或更换。本工具仅供自有设备的维修与研究。');

    // 页脚
    var footer = h('footer', { className: 'page-footer' },
      h('a', { className: 'repo-link', href: REPO_URL, target: '_blank', rel: 'noreferrer' },
        ICONS.github,
        h('span', null, '仓库链接 / 检查更新')),
      h('p', { className: 'author' }, '作者 Histion'));

    // 弹窗：识别结果
    var tagModal = tagDialog
      ? h(A.Modal, {
          open: true, zIndex: 1000, closable: false, keyboard: false, maskClosable: false,
          okText: '知道了', cancelButtonProps: { style: { display: 'none' } },
          onOk: function () { setTagDialog(null); }
        },
        h(DialogHead, {
          tone: tagDialog.ok ? 'ok' : 'bad',
          icon: tagDialog.ok ? ICONS.ok : ICONS.bad,
          title: tagDialog.ok ? '已识别到支持清零芯片' : '该芯片不支持清零'
        }),
        h('p', { className: 'dialog-text' }, tagDialog.message))
      : null;

    // 弹窗：重置确认
    var confirmModal = h(A.Modal, {
        open: confirmOpen, zIndex: 1000, okText: '确认重置', cancelText: '取消',
        okButtonProps: { danger: true },
        onCancel: function () { setConfirmOpen(false); },
        onOk: function () { setConfirmOpen(false); scan('reset'); }
      },
      h(DialogHead, { tone: 'warn', icon: ICONS.warn, title: '确认重置滤芯计数？' }),
      h('p', { className: 'dialog-text' },
        '重置只是把 NFC 芯片里的使用计数器清零，净化器将显示 100%。它不会清洁或恢复滤芯的实际过滤能力——滤芯已物理饱和时仍需清洗或更换。'));

    return h(A.ConfigProvider, {
      theme: {
        token: {
          colorPrimary: '#12a594',           // Radix teal9
          colorPrimaryHover: '#0d9b8a',      // teal10
          colorPrimaryActive: '#008573',     // teal11
          colorError: '#e5484d',             // Radix red9
          colorErrorHover: '#dc3e42',        // red10
          colorErrorActive: '#ce2c31',       // red11
          colorLink: '#008573',              // teal11（链接文字色阶）
          colorLinkHover: '#0d9b8a',
          colorText: '#1a211e',              // sage12
          colorTextSecondary: '#5f6563',     // sage11
          colorTextTertiary: '#7c8481',      // sage10
          colorTextQuaternary: '#b8bcba',    // sage8
          colorBorder: '#b8bcba',            // sage8
          colorBorderSecondary: '#d7dad9',   // sage6
          colorSplit: '#dfe2e0',             // sage5
          colorBgContainer: '#ffffff',
          colorBgLayout: '#f7f9f8',          // sage2
          borderRadius: 8,
          lineWidth: 0.5,                    // 全局 0.5px 边框
          fontSize: 14,
          motionDurationMid: '0.25s'         // 极简过渡：250ms
        }
      }
    }, h('div', { className: 'page' },
      header, nfcAlert, scanCard, errorAlert, resultCard, rawCard,
      compatCard, disclaimer, footer, tagModal, confirmModal));
  }

  var container = document.getElementById('root');
  ReactDOM.createRoot(container).render(h(App));
})();
