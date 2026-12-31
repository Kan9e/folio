package io.github.kan9e.folio;

import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.util.Base64;
import android.webkit.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import org.json.*;

final class Documents {
    private final Context app;
    private final ContentResolver resolver;
    private final Map<String, Uri> selected = new ConcurrentHashMap<>();
    private OutputStream output;
    private long remaining;

    Documents(Context context) {
        app = context;
        resolver = app.getContentResolver();
    }

    private static String type(String path) {
        if (path.endsWith(".js") || path.endsWith(".mjs")) return "text/javascript";
        if (path.endsWith(".woff2")) return "font/woff2";
        if (path.endsWith(".webmanifest")) return "application/manifest+json";
        String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(path.substring(path.lastIndexOf('.') + 1));
        return mime == null ? "application/octet-stream" : mime;
    }

    static WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
            Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
    }

    WebResourceResponse resource(Uri uri) {
        String path = uri.getPath();
        if (path == null || !path.startsWith("/") || path.contains("..") ||
                path.contains("\\") || path.indexOf(0) >= 0) return missing();
        Map<String, String> headers = new HashMap<>();
        headers.put("Cache-Control", "no-store");
        headers.put("X-Content-Type-Options", "nosniff");
        InputStream stream;
        String mime;
        try {
            if (path.startsWith("/_book/")) {
                Uri document = selected.get(path.substring(7));
                if (document == null) return missing();
                stream = resolver.openInputStream(document);
                if (stream == null) return missing();
                if ("prefix".equals(uri.getQuery())) {
                    byte[] prefix = new byte[5];
                    int n = 0;
                    try (InputStream in = stream) {
                        while (n < 5) {
                            int count = in.read(prefix, n, 5 - n);
                            if (count <= 0) break;
                            n += count;
                        }
                    }
                    stream = new ByteArrayInputStream(prefix, 0, n);
                }
                mime = "application/octet-stream";
                headers.put("Content-Security-Policy", "default-src 'none'; sandbox");
            } else {
                stream = app.getAssets().open(path.substring(1));
                mime = type(path);
            }
            return new WebResourceResponse(mime, mime.startsWith("text/") ? "UTF-8" : null,
                200, "OK", headers, stream);
        } catch (IOException | RuntimeException e) { return missing(); }
    }

    // Called on the activity's serial worker. Only paths selected via the
    // system picker are exposed, using opaque handles during this import.
    String list(Uri tree) throws Exception {
        selected.clear();
        String rootId = DocumentsContract.getTreeDocumentId(tree);
        String name = "Books";
        Uri root = DocumentsContract.buildDocumentUriUsingTree(tree, rootId);
        try (Cursor c = resolver.query(root, new String[]{Document.COLUMN_DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst() && !c.isNull(0)) name = c.getString(0);
        }
        JSONArray files = new JSONArray();
        String[] fields = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE};
        Deque<String[]> todo = new ArrayDeque<>();
        todo.add(new String[]{rootId, name.replace('/', '_')});
        Set<String> visited = new HashSet<>();
        while (!todo.isEmpty()) {
            String[] dir = todo.removeFirst();
            if (!visited.add(dir[0])) continue;
            Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, dir[0]);
            try (Cursor c = resolver.query(children, fields, null, null, null)) {
                if (c == null || c.getExtras().getBoolean(DocumentsContract.EXTRA_LOADING))
                    throw new IOException("Folder unavailable. Download the folder locally and retry.");
                while (c.moveToNext()) {
                    String id = c.getString(0), base = c.getString(1);
                    if (base == null || base.startsWith(".") || base.equals("__MACOSX")) continue;
                    String path = dir[1] + "/" + base.replace('/', '_');
                    String mime = c.isNull(2) ? "" : c.getString(2);
                    if (Document.MIME_TYPE_DIR.equals(mime)) {
                        todo.add(new String[]{id, path});
                    } else {
                        String key = UUID.randomUUID().toString();
                        selected.put(key, DocumentsContract.buildDocumentUriUsingTree(tree, id));
                        files.put(new JSONObject().put("key", key).put("path", path)
                            .put("size", c.isNull(3) ? 0L : c.getLong(3)).put("type", mime));
                    }
                }
            }
        }
        return new JSONObject().put("files", files).toString();
    }

    String begin(Uri target, long size) throws IOException {
        if (size < 0 || output != null) throw new IOException("Invalid export");
        OutputStream out = resolver.openOutputStream(target, "wt");
        if (out == null) throw new IOException("Cannot open destination");
        output = new BufferedOutputStream(out);
        remaining = size;
        return "{}";
    }

    String transfer(String op, JSONObject msg) throws Exception {
        switch (op) {
            case "release": selected.clear(); break;
            case "abort": abort(); break;
            case "write":
                String data = msg.getString("data");
                if (output == null || data.length() > 262144) throw new IOException("Invalid export chunk");
                byte[] bytes = Base64.decode(data, Base64.NO_WRAP);
                if (bytes.length > remaining) throw new IOException("Export size exceeded");
                output.write(bytes);
                remaining -= bytes.length;
                break;
            case "finish":
                if (output == null || remaining != 0) throw new IOException("Incomplete export");
                output.close();
                output = null;
                break;
            default: throw new IOException("Unknown file operation");
        }
        return "{}";
    }

    void abort() {
        if (output != null) {
            try { output.close(); } catch (IOException ignored) {}
            output = null;
        }
    }
    void clear() { abort(); selected.clear(); }
}
