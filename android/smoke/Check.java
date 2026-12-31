package io.github.kan9e.folio.test;

import android.app.*;
import android.content.Intent;
import android.os.Bundle;
import android.view.*;
import android.webkit.WebView;
import java.util.concurrent.*;

public final class Check extends Instrumentation {
    private String phase;
    private WebView web;
    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        phase = args.getString("phase");
        start();
    }
    private WebView find(View v) {
        if (v instanceof WebView) return (WebView)v;
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup)v;
            for (int i=0; i<g.getChildCount(); i++) {
                WebView w = find(g.getChildAt(i));
                if (w != null) return w;
            }
        }
        return null;
    }
    private String js(String expression) throws Exception {
        CompletableFuture<String> result = new CompletableFuture<>();
        runOnMainSync(() -> web.evaluateJavascript(expression, result::complete));
        return result.get(12, TimeUnit.SECONDS);
    }
    private void waitFor(String expression) throws Exception {
        for (int i=0; i<60; i++) {
            if ("true".equals(js(expression))) return;
            Thread.sleep(700);
        }
        throw new Exception(expression + " " + js("[location.href, document.body?.innerText?.slice(-500), typeof folio, window.folio?.metas?.length, window.checkError]"));
    }
    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Intent i = new Intent(Intent.ACTION_MAIN).setClassName("io.github.kan9e.folio","io.github.kan9e.folio.Reader");
            Activity a = startActivitySync(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            runOnMainSync(() -> web = find(a.getWindow().getDecorView()));
            waitFor("!!(window.folioBack && window.folio?.marks && folio.renderer.getContext().getParameter(7938))");
            if ("add".equals(phase)) {
                js("void folio.addFiles([new File(['Chapter one\\n\\nThe open book.'],'Folio-check.txt',{type:'text/plain'})]).catch(e=>window.checkError=String(e))");
            }
            waitFor("window.folio?.metas?.length===1 && folio.metas[0].pages>0");
            result.putString("result","FOLIO_OK " + phase + " " + js("[folio.metas[0].pages,navigator.userAgent]"));
            finish(Activity.RESULT_OK, result);
        } catch (Throwable e) {
            result.putString("failure",e.toString());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
