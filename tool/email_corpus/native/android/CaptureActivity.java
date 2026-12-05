package dev.fnh.corpus.android;

import android.app.Activity;
import android.content.pm.PackageInfo;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.json.JSONTokener;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Measures the fixture DOM through the installed android.webkit.WebView. */
public final class CaptureActivity extends Activity {
    private static final int VIEWPORT_HEIGHT = 900;
    private static final String CAPTURE_RESULT = "window.__fnhFixtureCapture";

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final JSONArray results = new JSONArray();
    private FrameLayout container;
    private JSONArray jobs;
    private JSONObject platform;
    private String script;
    private WebView currentView;
    private int index;
    private boolean finished;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        container = new FrameLayout(this);
        container.setClipChildren(false);
        setContentView(container);

        try {
            JSONObject input = new JSONObject(readAsset("jobs.json"));
            jobs = input.getJSONArray("jobs");
            script = input.getString("script");
            PackageInfo provider = WebView.getCurrentWebViewPackage();
            if (provider == null) throw new IllegalStateException("No Android WebView provider");
            platform = new JSONObject()
                    .put("engine", "Android WebView")
                    .put("model", Build.MODEL)
                    .put("androidRelease", Build.VERSION.RELEASE)
                    .put("apiLevel", Build.VERSION.SDK_INT)
                    .put("package", provider.packageName)
                    .put("version", provider.versionName)
                    .put("density", getResources().getDisplayMetrics().density);
            if (jobs.length() == 0) throw new IllegalArgumentException("No capture jobs");
            next();
        } catch (Exception error) {
            fail(error);
        }
    }

    private void next() throws JSONException, IOException {
        if (index == jobs.length()) {
            writeResult(results.toString());
            finished = true;
            finish();
            return;
        }

        JSONObject job = jobs.getJSONObject(index);
        int width = job.getInt("width");
        if (width <= 0 || width > 4096) throw new IllegalArgumentException("Invalid fixture width");

        WebView view = new WebView(this);
        currentView = view;
        float density = getResources().getDisplayMetrics().density;
        // WebView rounds its CSS viewport up after converting physical pixels.
        container.addView(view, new FrameLayout.LayoutParams(
                (int) (width * density), (int) (VIEWPORT_HEIGHT * density)));
        view.setHorizontalScrollBarEnabled(false);
        view.setVerticalScrollBarEnabled(false);
        WebSettings settings = view.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(false);
        settings.setSupportZoom(false);
        settings.setTextZoom(100);
        settings.setBlockNetworkLoads(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);

        view.setWebViewClient(new WebViewClient() {
            private boolean scheduled;

            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                String scheme = request.getUrl().getScheme();
                if ("data".equals(scheme) || "about".equals(scheme)) return null;
                return new WebResourceResponse("text/plain", "UTF-8",
                        new ByteArrayInputStream(new byte[0]));
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return true;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                if (view == currentView && !scheduled) {
                    scheduled = true;
                    startCapture(view, job, width);
                }
            }
        });
        handler.postDelayed(() -> {
            if (view == currentView) {
                fail(new IllegalStateException("Timed out capturing " + job.optString("key")));
            }
        }, 15000);
        view.loadDataWithBaseURL("https://corpus.invalid/example-" + index + ".html",
                job.getString("html"), "text/html", "UTF-8", null);
    }

    private void startCapture(WebView view, JSONObject job, int width) {
        // A failed decode leaves a measurable broken-image placeholder.
        view.evaluateJavascript("(async () => {" +
                "try {" +
                "await Promise.all(Array.from(document.images, image => " +
                "image.decode ? image.decode().catch(() => {}) : null));" +
                "if (document.fonts) await document.fonts.ready;" +
                CAPTURE_RESULT + " = (" + script + ");" +
                "} catch (error) {" +
                CAPTURE_RESULT + " = { error: String(error) };" +
                "}" +
                "})()", (ignored) -> waitForCapture(view, job, width));
    }

    private void waitForCapture(WebView view, JSONObject job, int width) {
        if (view != currentView) return;
        view.evaluateJavascript(CAPTURE_RESULT, (value) -> {
            if (view != currentView) return;
            if ("null".equals(value)) {
                handler.postDelayed(() -> waitForCapture(view, job, width), 30);
                return;
            }
            capture(view, job, width, value);
        });
    }

    private void capture(WebView view, JSONObject job, int width, String value) {
        if (view != currentView) return;
        try {
            Object decoded = new JSONTokener(value).nextValue();
            JSONObject dump = decoded instanceof JSONObject
                    ? (JSONObject) decoded
                    : new JSONObject((String) decoded);
            if (dump.has("error")) throw new IllegalStateException(dump.getString("error"));
            if (dump.getInt("width") != width) {
                throw new IllegalStateException("Unexpected CSS viewport for " + job.getString("key")
                        + ": " + dump.getInt("width") + " instead of " + width);
            }
            dump.put("id", job.getString("id"));
            dump.put("key", job.getString("key"));
            dump.put("platform", platform);
            results.put(dump);
            disposeWebView();
            index++;
            handler.post(() -> {
                try {
                    next();
                } catch (Exception error) {
                    fail(error);
                }
            });
        } catch (Exception error) {
            fail(error);
        }
    }

    private String readAsset(String name) throws IOException {
        try (InputStream input = getAssets().open(name)) {
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            byte[] buffer = new byte[4096];
            for (int count; (count = input.read(buffer)) != -1; ) output.write(buffer, 0, count);
            return new String(output.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    private void writeResult(String json) throws IOException {
        File pending = new File(getFilesDir(), "capture.pending");
        try (FileOutputStream output = new FileOutputStream(pending)) {
            output.write(json.getBytes(StandardCharsets.UTF_8));
        }
        if (!pending.renameTo(new File(getFilesDir(), "capture.json"))) {
            throw new IOException("Unable to publish WebView capture");
        }
    }

    private void fail(Exception error) {
        if (finished) return;
        finished = true;
        disposeWebView();
        try {
            writeResult(new JSONObject().put("error", error.toString()).toString());
        } catch (Exception writeError) {
            android.util.Log.e("FnhCapture", "Unable to write failure", writeError);
        }
        finish();
    }

    private void disposeWebView() {
        handler.removeCallbacksAndMessages(null);
        WebView view = currentView;
        currentView = null;
        if (view != null) {
            container.removeView(view);
            view.destroy();
        }
    }

    @Override
    protected void onDestroy() {
        disposeWebView();
        super.onDestroy();
    }
}
