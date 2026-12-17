package pl.notuja.app;

import android.content.Context;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.SystemClock;
import android.util.Base64;
import android.util.Log;
import java.io.File;
import java.nio.file.Files;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Natywne nagrywanie wykładu w częściach M4A (AAC, mono), niezależne od WebView. Gotowe części zostają
 * na dysku, aż strona potwierdzi wysyłkę ("delete"), więc przetrwają brak internetu i przeładowanie strony.
 *
 * Nazwa gotowej części: sesja_indeks_poczatekMs_dlugoscMs.m4a. Część w trakcie nagrywania ma trzy pola
 * (bez długości) i nie trafia na listę. Pauza i przerwanie zamykają bieżącą część, wznowienie zaczyna następną.
 * Wszystko działa na jednym wątku, więc stan nie wymaga synchronizacji.
 */
final class SegmentRecorder {

    interface Reply {
        void send(JSONObject result);
    }

    private static final String TAG = "NotujaRecorder";
    private static final int BIT_RATE = 48000;
    private static final long MIN_SEGMENT_MS = 10_000L;
    private static final long MAX_SEGMENT_MS = 30L * 60_000L;
    private static SegmentRecorder instance;

    private final Context app;
    private final File dir;
    private final Handler handler;

    /** idle, recording, paused, interrupted. Czytany także z innych wątków (isActive). */
    private volatile String state = "idle";
    private MediaRecorder rec;
    private File current;
    private String session = "";
    private String title = "";
    private int index;
    private long baseMs;
    private long segmentMs = 120_000L;
    private long firstSegmentMs = 120_000L;
    private boolean firstSegment;
    private long segmentStart;

    static synchronized SegmentRecorder get(Context context) {
        if (instance == null) {
            instance = new SegmentRecorder(context.getApplicationContext());
        }
        return instance;
    }

    private SegmentRecorder(Context app) {
        this.app = app;
        dir = new File(app.getFilesDir(), "nagrania");
        if (!dir.isDirectory() && !dir.mkdirs()) {
            Log.w(TAG, "Nie udało się utworzyć katalogu nagrań");
        }
        HandlerThread thread = new HandlerThread("NotujaRecorder");
        thread.start();
        handler = new Handler(thread.getLooper());
    }

    boolean isActive() {
        return !"idle".equals(state);
    }

    /** Wywołanie ze strony. Wynik zawsze przez reply, na wątku nagrywania. */
    void call(String method, JSONObject args, Reply reply) {
        handler.post(() -> {
            JSONObject out;
            try {
                out = run(method, args);
            } catch (Throwable t) {
                Log.w(TAG, method, t);
                out = result(false, "failed");
            }
            reply.send(out);
        });
    }

    /** Zamyka bieżącą część, zanim proces zniknie (usługa niszczona). Czeka najwyżej 2 s. */
    void stopBlocking() {
        if (!isActive()) {
            return;
        }
        CountDownLatch done = new CountDownLatch(1);
        handler.post(() -> {
            try {
                stop();
            } finally {
                done.countDown();
            }
        });
        try {
            done.await(2, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private JSONObject run(String method, JSONObject a) throws Exception {
        switch (method) {
            case "start":
                return start(a);
            case "pause":
                if ("recording".equals(state)) {
                    closeSegment();
                    state = "paused";
                }
                return status();
            case "resume":
                return resume();
            case "stop":
                stop();
                return result(true, null);
            case "status":
                return status();
            case "list":
                return result(true, null).put("segments", list());
            case "read": {
                File f = segment(a.optString("name"));
                if (f == null) {
                    return result(false, "missing");
                }
                return result(true, null).put("data", Base64.encodeToString(Files.readAllBytes(f.toPath()), Base64.NO_WRAP));
            }
            case "delete": {
                File f = segment(a.optString("name"));
                return result(f == null || f.delete(), null);
            }
            default:
                return result(false, "unknown");
        }
    }

    private JSONObject start(JSONObject a) throws JSONException {
        String s = a.optString("session");
        if (s.isEmpty() || s.contains("_") || s.contains("/")) {
            return result(false, "session");
        }
        segmentMs = clamp(a.optLong("segmentMs", 120_000L));
        title = a.optString("title", "");
        if (isActive()) {
            // Ta sama sesja: tylko nowe ustawienia. Inna: poprzednia kończy się, jej części czekają na wysyłkę.
            if (s.equals(session)) {
                return result(true, null);
            }
            stop();
        }
        firstSegmentMs = clamp(a.optLong("firstSegmentMs", segmentMs));
        session = s;
        index = a.optInt("index", 0);
        baseMs = Math.max(0L, a.optLong("offsetMs", 0L));
        firstSegment = true;
        if (!openSegment()) {
            state = "idle";
            return result(false, "failed");
        }
        state = "recording";
        scheduleTick();
        return result(true, null);
    }

    private JSONObject resume() throws JSONException {
        if ("recording".equals(state)) {
            return result(true, null);
        }
        if (!isActive()) {
            return result(false, "idle");
        }
        if (!openSegment()) {
            state = "interrupted";
            return result(false, "failed");
        }
        state = "recording";
        scheduleTick();
        return result(true, null);
    }

    private void stop() {
        closeSegment();
        state = "idle";
        handler.removeCallbacks(tick);
    }

    private boolean openSegment() {
        current = new File(dir, session + "_" + index + "_" + baseMs + ".m4a");
        // 32 kHz wystarcza do mowy; gdyby urządzenie go nie przyjęło, druga próba z 44,1 kHz.
        for (int rate : new int[] { 32000, 44100 }) {
            MediaRecorder r = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? new MediaRecorder(app) : new MediaRecorder();
            try {
                r.setAudioSource(MediaRecorder.AudioSource.MIC);
                r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4);
                r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC);
                r.setAudioChannels(1);
                r.setAudioSamplingRate(rate);
                r.setAudioEncodingBitRate(BIT_RATE);
                r.setOutputFile(current.getAbsolutePath());
                r.setOnErrorListener((mr, what, extra) -> handler.post(() -> onError(mr)));
                r.prepare();
                r.start();
                rec = r;
                segmentStart = SystemClock.elapsedRealtime();
                return true;
            } catch (Exception e) {
                Log.w(TAG, "MediaRecorder " + rate + " Hz", e);
                r.release();
                deleteQuietly(current);
            }
        }
        current = null;
        return false;
    }

    /** Kończy bieżący plik i nadaje mu nazwę z długością (od tej chwili jest na liście). */
    private void closeSegment() {
        if (rec == null) {
            return;
        }
        long dur = segmentElapsed();
        boolean ok = true;
        try {
            rec.stop();
        } catch (RuntimeException e) {
            ok = false; // za krótko, plik bez dźwięku
        }
        rec.release();
        rec = null;
        segmentStart = 0L;
        if (current != null) {
            File done = new File(dir, session + "_" + index + "_" + baseMs + "_" + dur + ".m4a");
            if (!ok || current.length() == 0 || !current.renameTo(done)) {
                deleteQuietly(current);
            }
        }
        current = null;
        baseMs += dur;
        index++;
        firstSegment = false;
    }

    private void onError(MediaRecorder mr) {
        if (mr != rec) {
            return;
        }
        Log.w(TAG, "Błąd MediaRecorder, zaczynam nową część");
        closeSegment();
        state = openSegment() ? "recording" : "interrupted";
    }

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!"recording".equals(state) || rec == null) {
                return;
            }
            if (segmentElapsed() >= (firstSegment ? firstSegmentMs : segmentMs)) {
                closeSegment();
                if (!openSegment()) {
                    state = "interrupted";
                    return;
                }
            }
            handler.postDelayed(this, 1000L);
        }
    };

    private void scheduleTick() {
        handler.removeCallbacks(tick);
        handler.postDelayed(tick, 1000L);
    }

    private long segmentElapsed() {
        return segmentStart > 0L ? SystemClock.elapsedRealtime() - segmentStart : 0L;
    }

    private JSONObject status() throws JSONException {
        int amp = 0;
        if (rec != null) {
            try {
                amp = rec.getMaxAmplitude();
            } catch (RuntimeException ignored) {
                // nic, poziom 0
            }
        }
        return result(true, null)
            .put("state", state)
            .put("session", session)
            .put("title", title)
            .put("index", index)
            .put("offsetMs", baseMs)
            .put("elapsedMs", baseMs + segmentElapsed())
            .put("segmentMs", segmentMs)
            .put("level", Math.min(1.0, amp / 32767.0 * 1.5));
    }

    private JSONArray list() throws JSONException {
        JSONArray out = new JSONArray();
        File[] files = dir.listFiles();
        if (files == null) {
            return out;
        }
        for (File f : files) {
            String name = f.getName();
            if (!name.endsWith(".m4a")) {
                continue;
            }
            String[] p = name.substring(0, name.length() - 4).split("_");
            if (p.length == 3) {
                // Część urwana razem z procesem (bez zamknięcia pliku MP4 nie da się jej odtworzyć).
                if (!f.equals(current)) {
                    deleteQuietly(f);
                }
                continue;
            }
            if (p.length != 4) {
                continue;
            }
            try {
                out.put(
                    new JSONObject()
                        .put("name", name)
                        .put("session", p[0])
                        .put("index", Integer.parseInt(p[1]))
                        .put("offsetMs", Long.parseLong(p[2]))
                        .put("durationMs", Long.parseLong(p[3]))
                );
            } catch (NumberFormatException ignored) {
                // obcy plik, pomijamy
            }
        }
        return out;
    }

    /** Gotowa część o tej nazwie albo null (nazwa spoza katalogu nagrań jest odrzucana). */
    private File segment(String name) {
        if (name == null || !name.endsWith(".m4a") || name.contains("/") || name.split("_").length != 4) {
            return null;
        }
        File f = new File(dir, name);
        return f.isFile() ? f : null;
    }

    private static long clamp(long ms) {
        return Math.max(MIN_SEGMENT_MS, Math.min(MAX_SEGMENT_MS, ms));
    }

    private static JSONObject result(boolean ok, String error) {
        JSONObject o = new JSONObject();
        try {
            o.put("ok", ok);
            if (error != null) {
                o.put("error", error);
            }
        } catch (JSONException ignored) {
            // nie zdarza się dla tych kluczy
        }
        return o;
    }

    private static void deleteQuietly(File f) {
        if (f != null && f.exists() && !f.delete()) {
            Log.w(TAG, "Nie udało się usunąć " + f.getName());
        }
    }
}
