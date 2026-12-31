// Folio Android - GPL-3.0
package io.github.kan9e.folio;

import android.app.Activity;
import android.content.*;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

public final class Reader extends Activity {
    private static final String ORIGIN = "https://appassets.androidplatform.net";
    private static final String HOME = ORIGIN + "/index.html?dev";
    private static final int OPEN = 1, TREE = 2, SAVE = 3;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private WebView web;
    private WebMessagePort port;
    private ValueCallback<Uri[]> chooser;
    private Documents docs;
    private int picker;
    private long size;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        docs = new Documents(getApplicationContext());
        web = new WebView(this);
        web.setBackgroundColor(0xffe6e3db);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setTextZoom(100);
        settings.setMediaPlaybackRequiresUserGesture(true);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri uri = r.getUrl();
                if (!"appassets.androidplatform.net".equalsIgnoreCase(uri.getHost())) return null;
                if (!"https".equals(uri.getScheme()) || !"GET".equals(r.getMethod())) return Documents.missing();
                return docs.resource(uri);
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                if (!r.isForMainFrame()) return true;
                if (HOME.equals(r.getUrl().toString())) return false;
                if (r.hasGesture() && "https".equals(r.getUrl().getScheme())) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, r.getUrl())); }
                    catch (ActivityNotFoundException ignored) {}
                }
                return true;
            }
            @Override public void onPageStarted(WebView v, String url, Bitmap icon) {
                reset();
            }
            @Override public void onPageFinished(WebView v, String url) {
                if (port != null || !HOME.equals(url) || !HOME.equals(v.getUrl())) return;
                WebMessagePort[] pair = v.createWebMessageChannel();
                port = pair[0];
                port.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
                    @Override public void onMessage(WebMessagePort from, WebMessage m) {
                        if (from != port || !HOME.equals(web.getUrl())) return;
                        handle(from, m.getData());
                    }
                });
                v.postWebMessage(new WebMessage("folio-native", new WebMessagePort[]{pair[1]}), Uri.parse(ORIGIN));
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> result, FileChooserParams params) {
                if (picker != 0 || !HOME.equals(v.getUrl())) return false;
                Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE);
                String[] types = params.getAcceptTypes();
                // Many EPUB/text providers label files as application/octet-stream.
                i.setType(types.length == 1 && "image/*".equals(types[0]) ? "image/*" : "*/*");
                i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, params.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE);
                chooser = result;
                try { launch(i, OPEN); }
                catch (RuntimeException e) { chooser = null; result.onReceiveValue(null); }
                return true;
            }
        });
        FrameLayout container = new FrameLayout(this);
        container.addView(web);
        setContentView(container);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            container.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(bars.left, bars.top, bars.right, bars.bottom);
                return WindowInsets.CONSUMED;
            });
            if (getWindow().getInsetsController() != null)
                getWindow().getInsetsController().setSystemBarsAppearance(
                    WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
                    WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
        }
        web.loadUrl(HOME);
    }

    private void launch(Intent i, int request) {
        startActivityForResult(i, request);
        picker = request;
    }

    private void handle(WebMessagePort from, String payload) {
        try {
            if (picker != 0) throw new IOException("Document picker busy");
            JSONObject msg = new JSONObject(payload);
            String op = msg.getString("op");
            if ("folder".equals(op)) {
                launch(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), TREE);
            } else if ("save".equals(op)) {
                String mime = msg.getString("type");
                if (!"application/pdf".equals(mime) && !"application/zip".equals(mime))
                    throw new IOException("Unsupported format");
                size = msg.getLong("size");
                String title = msg.getString("name").replace('/', '_').replace('\\', '_');
                launch(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime).putExtra(Intent.EXTRA_TITLE, title), SAVE);
            } else {
                work(from, () -> docs.transfer(op, msg));
            }
        } catch (Exception e) { reply(from, error(e)); }
    }

    @Override protected void onActivityResult(int code, int status, Intent result) {
        super.onActivityResult(code, status, result);
        if (code != picker) return;
        picker = 0;
        boolean ok = status == RESULT_OK && result != null;
        if (code == OPEN) {
            ValueCallback<Uri[]> callback = chooser;
            chooser = null;
            if (callback == null) return;
            List<Uri> list = new ArrayList<>();
            if (ok) {
                ClipData data = result.getClipData();
                if (data != null) {
                    for (int i = 0; i < data.getItemCount(); i++) add(list, data.getItemAt(i).getUri());
                } else add(list, result.getData());
            }
            callback.onReceiveValue(list.isEmpty() ? null : list.toArray(new Uri[0]));
            return;
        }
        if (port == null) return;
        Uri uri = ok ? result.getData() : null;
        if (uri == null || !"content".equals(uri.getScheme())) {
            reply(port, "{\"cancelled\":true}");
        } else if (code == TREE) work(port, () -> docs.list(uri));
        else if (code == SAVE) {
            long expected = size;
            work(port, () -> docs.begin(uri, expected));
        }
    }

    private static void add(List<Uri> list, Uri uri) {
        if (uri != null && "content".equals(uri.getScheme())) list.add(uri);
    }

    private void work(WebMessagePort from, Callable<String> task) {
        worker.execute(() -> {
            try { reply(from, task.call()); }
            catch (Exception e) { docs.abort(); reply(from, error(e)); }
        });
    }

    private static String error(Exception e) {
        return "{\"error\":" + JSONObject.quote(e.getMessage() == null ? "File operation failed" : e.getMessage()) + "}";
    }

    private void reply(WebMessagePort to, String json) {
        runOnUiThread(() -> { if (to == port && to != null) to.postMessage(new WebMessage(json)); });
    }

    private void reset() {
        if (port != null) port.close();
        port = null;
        picker = 0;
        if (chooser != null) chooser.onReceiveValue(null);
        chooser = null;
        worker.execute(docs::clear);
    }

    @Override public void onBackPressed() {
        web.evaluateJavascript("!!window.folioBack?.()", value -> {
            if (!"true".equals(value) && !isFinishing()) moveTaskToBack(true);
        });
    }
    @Override protected void onPause() {
        web.evaluateJavascript("window.folio?.saveNow?.()", null);
        web.onPause();
        super.onPause();
    }
    @Override protected void onResume() { super.onResume(); web.onResume(); }
    @Override protected void onDestroy() {
        reset();
        worker.shutdown();
        if (web.getParent() instanceof ViewGroup) ((ViewGroup)web.getParent()).removeView(web);
        web.destroy();
        super.onDestroy();
    }
}
