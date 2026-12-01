package cn.histion.filterreset;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.graphics.Color;
import android.nfc.NfcAdapter;
import android.nfc.Tag;
import android.nfc.tech.NfcA;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;

import org.json.JSONObject;

/**
 * 小米空净滤芯助手 —— WebView 混合架构。
 * 原生层只负责 NFC（ReaderMode + NfcA 原始指令），界面由 assets 内的
 * React + Ant Design + Radix Colors 页面渲染，通过 JS 桥接通信。
 */
public class MainActivity extends Activity implements NfcAdapter.ReaderCallback {

    private WebView webView;
    private volatile boolean busy = false;
    private volatile boolean pendingReset = false;

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        webView = new WebView(this);
        webView.setBackgroundColor(Color.parseColor("#F7F9F8"));
        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(false);
        s.setTextZoom(100);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        webView.addJavascriptInterface(new NfcBridge(), "AndroidNfc");
        webView.loadUrl("file:///android_asset/index.html");
        setContentView(webView);
    }

    @Override
    protected void onResume() {
        super.onResume();
        enableReaderMode();
    }

    @Override
    protected void onPause() {
        NfcAdapter adapter = NfcAdapter.getDefaultAdapter(this);
        if (adapter != null) adapter.disableReaderMode(this);
        super.onPause();
    }

    private void enableReaderMode() {
        NfcAdapter adapter = NfcAdapter.getDefaultAdapter(this);
        if (adapter == null) return;
        adapter.enableReaderMode(this, this,
                NfcAdapter.FLAG_READER_NFC_A | NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK, null);
    }

    /** ReaderMode 回调：在后台线程执行协议事务，结果经 JS 桥推给页面。 */
    @Override
    public void onTagDiscovered(Tag tag) {
        if (busy) return;
        busy = true;
        final boolean resetMode = pendingReset;

        NfcA nfcA = null;
        try {
            nfcA = NfcA.get(tag);
            if (nfcA == null) throw new Exception("不是 NfcA / NTAG 标签");
            nfcA.connect();

            byte[] uid = tag.getId();
            if (uid == null || uid.length < 7) throw new Exception("读取 UID 失败");
            String uidHex = XiaomiFilterProtocol.hex(subarray(uid, 0, 7));

            // 第一步：PWD_AUTH 认证，判定是否为小米滤芯
            byte[] pwd = XiaomiFilterProtocol.derivePassword(subarray(uid, 0, 7));
            byte[] pack = nfcA.transceive(XiaomiFilterProtocol.pwdAuthCommand(pwd));
            boolean supported = pack != null && pack.length == 2
                    && (pack[0] & 0xFF) == 0x00 && (pack[1] & 0xFF) == 0x00;
            emit("tag", new JSONObject().put("supported", supported));
            if (!supported) return; // 认证失败：绝不写入

            if (resetMode) {
                int before = XiaomiFilterProtocol.decodeCounter(readPage(nfcA, 8));
                nfcA.transceive(XiaomiFilterProtocol.resetCommand());
                int after = XiaomiFilterProtocol.decodeCounter(readPage(nfcA, 8));
                if (after != 0) throw new Exception("回读验证失败，请保持手机贴紧滤芯重试");
                emit("reset", new JSONObject()
                        .put("uid", uidHex)
                        .put("productCode", XiaomiFilterProtocol.decodeProductCode(
                                readPage(nfcA, 4), readPage(nfcA, 5)))
                        .put("before", before));
            } else {
                emit("read", new JSONObject()
                        .put("uid", uidHex)
                        .put("productCode", XiaomiFilterProtocol.decodeProductCode(
                                readPage(nfcA, 4), readPage(nfcA, 5)))
                        .put("counter", XiaomiFilterProtocol.decodeCounter(readPage(nfcA, 8)))
                        .put("p4", XiaomiFilterProtocol.hex(readPage(nfcA, 4)))
                        .put("p5", XiaomiFilterProtocol.hex(readPage(nfcA, 5)))
                        .put("p6", XiaomiFilterProtocol.hex(readPage(nfcA, 6)))
                        .put("p7", XiaomiFilterProtocol.hex(readPage(nfcA, 7)))
                        .put("p8", XiaomiFilterProtocol.hex(readPage(nfcA, 8))));
            }
        } catch (Exception e) {
            String msg = e.getMessage() == null ? e.toString() : e.getMessage();
            emitError(msg);
        } finally {
            if (nfcA != null) {
                try { nfcA.close(); } catch (Exception ignored) {}
            }
            busy = false;
            pendingReset = false;
        }
    }

    private byte[] readPage(NfcA nfcA, int page) throws Exception {
        byte[] resp = nfcA.transceive(XiaomiFilterProtocol.readCommand(page));
        if (resp == null || resp.length < 4) throw new Exception("读取第 " + page + " 页失败");
        return subarray(resp, 0, 4);
    }

    private static byte[] subarray(byte[] src, int off, int len) {
        byte[] out = new byte[len];
        System.arraycopy(src, off, out, 0, len);
        return out;
    }

    /** 把事件推送到 WebView 里的 window.__nfcEvent。 */
    private void emit(String event, JSONObject data) {
        JSONObject payload = new JSONObject();
        try {
            payload.put("event", event);
            payload.put("data", data);
        } catch (Exception ignored) {}
        final String js = "window.__nfcEvent(" + payload + ");";
        runOnUiThread(() -> webView.evaluateJavascript(js, null));
    }

    private void emitError(String message) {
        try {
            emit("error", new JSONObject().put("message", message));
        } catch (Exception ignored) {}
    }

    /** JS 桥：页面通过 window.AndroidNfc 调用。 */
    private class NfcBridge {
        @JavascriptInterface
        public boolean isNfcSupported() {
            return NfcAdapter.getDefaultAdapter(MainActivity.this) != null;
        }

        @JavascriptInterface
        public boolean isNfcEnabled() {
            NfcAdapter a = NfcAdapter.getDefaultAdapter(MainActivity.this);
            return a != null && a.isEnabled();
        }

        /** mode: "read" 读取寿命 / "reset" 重置计数。设置后等标签贴近触发。 */
        @JavascriptInterface
        public void startScan(String mode) {
            pendingReset = "reset".equals(mode);
        }
    }
}
