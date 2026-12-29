package net.lyu323.auroraboot;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.BufferedReader;
import java.io.InputStreamReader;

/**
 * 极光开机动画预览器：纯 framework Canvas 实时重绘四套动画，与 bootanimation.zip 的
 * 帧生成器（tools/gen_frames.py）视觉一致。零权限、零联网、零 assets、无后台服务。
 */
public final class MainActivity extends Activity {

    private final Handler ui = new Handler(Looper.getMainLooper());
    private float dens;
    private LinearLayout box;
    private PreviewView preview;
    private TextView info, liveState;
    private boolean busy = false;
    private int theme = 0; // 0 aurora / 1 abyss / 2 minimal / 3 nebula
    private static final String[] NAMES = {"极光晶核", "深渊心跳", "新星诞生", "星云涡旋"};
    private static final String[] KEYS = {"aurora", "abyss", "minimal", "nebula"};

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        dens = getResources().getDisplayMetrics().density;
        getWindow().setStatusBarColor(Color.TRANSPARENT);
        getWindow().setNavigationBarColor(Color.TRANSPARENT);

        ScrollView sv = new ScrollView(this);
        sv.setFillViewport(true);
        box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(14), dp(24), dp(14), dp(28));
        sv.addView(box, new ScrollView.LayoutParams(-1, -2));
        setContentView(sv);

        TextView title = text("极光开机动画", 22f, 0xFFF2F8FC);
        title.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        box.addView(title);
        TextView sub = text("AuroraBootAnim · 4 套预览 · 纯本地绘制", 10f, 0xFFA9C6D2);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(14);
        box.addView(sub, lp);

        preview = new PreviewView(this);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(-1, dp(440));
        plp.bottomMargin = dp(12);
        box.addView(preview, plp);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        final TextView[] chips = new TextView[NAMES.length];
        for (int i = 0; i < NAMES.length; i++) {
            final int p = i;
            TextView c = chip(NAMES[i]);
            chips[i] = c;
            c.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) {
                    theme = p;
                    preview.setTheme(p);
                    for (int j = 0; j < chips.length; j++) paintChip(chips[j], j == p);
                    info.setText(hint(p));
                }
            });
            row.addView(c);
            paintChip(c, i == theme);
        }
        box.addView(row);

        LinearLayout card = card();
        info = text(hint(theme), 11f, 0xFFF2F8FC);
        info.setLineSpacing(dp(3), 1f);
        card.addView(info);
        TextView copy = chip("复制切换命令");
        paintChip(copy, false);
        copy.setTextColor(0xFFF2F8FC);
        copy.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) {
                ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null) {
                    cm.setPrimaryClip(ClipData.newPlainText("auroraboot",
                            "sh /data/adb/modules/aurora_bootanim/bin/bootanim.sh apply " + KEYS[theme]));
                    Toast.makeText(MainActivity.this, "已复制切换命令", Toast.LENGTH_SHORT).show();
                }
            }
        });
        LinearLayout.LayoutParams cp = new LinearLayout.LayoutParams(-1, -2);
        cp.topMargin = dp(8);
        card.addView(copy, cp);

        LinearLayout live = card();
        TextView lh = text("临时 root / 软重启即时预览", 12f, 0xFFF2F8FC);
        lh.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        live.addView(lh);
        TextView ld = text("不刷模块、不改系统分区、不需完整重启：一次性 shell 授权后走 AOSP 调试通道手动拉起 bootanim。软重启不重走开机流程，这条通道同样有效。未刷模块时请把对应 zip 放到 /sdcard/Download/。", 10f, 0xFFA9C6D2);
        ld.setLineSpacing(dp(3), 1f);
        LinearLayout.LayoutParams ldp = new LinearLayout.LayoutParams(-1, -2);
        ldp.topMargin = dp(6); ldp.bottomMargin = dp(8);
        live.addView(ld, ldp);
        liveState = text("点「查看状态」读取当前调试通道", 10f, 0xFF7FF0C6);
        liveState.setLineSpacing(dp(3), 1f);
        live.addView(liveState);
        final String[] liveNames = {"播放当前预设", "停止动画", "软重启并播放", "查看状态"};
        View.OnClickListener[] liveLs = new View.OnClickListener[liveNames.length];
        for (int i = 0; i < liveNames.length; i++) {
            final int m = i;
            liveLs[i] = new View.OnClickListener() {
                @Override public void onClick(View v) { doPreview(m); }
            };
        }
        live.addView(buttonRow(liveNames, liveLs));

        LinearLayout safe = card();
        TextView st = text("只替换第二屏 bootanimation.zip，不动第一屏 splash；30fps / 96 帧、360×800 等比、ZIP 为存储模式、PNG 为 RGB 24 位、desc.txt 为 LF。模块 systemless 覆盖，写前备份原动画，随时可切换与还原。即时预览仅在点击后做一次 su 调用，命令由内部常量构成。不联网、无后台服务、不改系统分区。", 10f, 0xFFA9C6D2);
        st.setLineSpacing(dp(3), 1f);
        safe.addView(st);
    }

    private String hint(int p) {
        switch (p) {
            case 1: return "深渊心跳 · 暗红渐变 / 心跳破碎环 / 血月裂隙 / 心电波形；360×800、30fps、96 帧（进场 36 + 无缝循环 60）。";
            case 2: return "新星诞生 · 24 道射线星爆 / 同心环 / 冷白金扫描光带；体积最小，低配机首帧最快。";
            case 3: return "星云涡旋 · 三条对数螺旋臂 / 涡旋吸积环 / 46 星团闪烁；紫青渐变，循环首尾严格连续。";
            default: return "极光晶核 · 双螺旋能量流 / 六边晶核 / 青蓝紫绸带；360×800 等比、30fps / 96 帧，part0 进场、part1 无缝循环直到系统就绪。";
        }
    }

    private TextView text(String s, float size, int color) {
        TextView t = new TextView(this);
        t.setText(s); t.setTextSize(size); t.setTextColor(color);
        t.setIncludeFontPadding(false);
        return t;
    }

    private LinearLayout card() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(14), dp(12), dp(14), dp(12));
        android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
        g.setColor(Color.argb(42, 8, 24, 34));
        g.setCornerRadius(22 * dens);
        g.setStroke(Math.max(1, (int) dens), Color.argb(70, 127, 240, 198));
        c.setBackground(g);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(12);
        box.addView(c, lp);
        return c;
    }

    private TextView chip(String s) {
        TextView t = new TextView(this);
        t.setText(s); t.setTextSize(11f); t.setGravity(Gravity.CENTER);
        t.setPadding(dp(8), dp(9), dp(8), dp(9));
        t.setClickable(true);
        return t;
    }

    private void paintChip(TextView t, boolean on) {
        android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
        g.setColor(on ? Color.argb(190, 127, 240, 198) : Color.argb(30, 8, 24, 34));
        g.setCornerRadius(14 * dens);
        g.setStroke(Math.max(1, (int) dens), Color.argb(on ? 150 : 60, 127, 240, 198));
        t.setBackground(g);
        t.setTextColor(on ? 0xFF08202A : 0xFFF2F8FC);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -2, 1f);
        lp.setMargins(dp(2), dp(4), dp(2), dp(2));
        t.setLayoutParams(lp);
    }

    private LinearLayout buttonRow(String[] names, View.OnClickListener... ls) {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.HORIZONTAL);
        for (int i = 0; i < names.length; i++) {
            TextView b = chip(names[i]);
            paintChip(b, false);
            b.setTextColor(0xFFF2F8FC);
            b.setOnClickListener(ls[i]);
            r.addView(b);
        }
        return r;
    }

    /** 一次性 root shell：命令全部由内部常量构成，不接受用户输入。 */
    private boolean checkRoot() {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", "id -u"});
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()), 256);
            String s = r.readLine();
            p.waitFor();
            return s != null && s.trim().equals("0");
        } catch (Throwable ignored) {
            return false;
        } finally {
            if (p != null) p.destroy();
        }
    }

    private String execSu(String cmd) {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()), 4096);
            StringBuilder b = new StringBuilder();
            String s;
            while ((s = r.readLine()) != null) b.append(s).append('\n');
            p.waitFor();
            return b.toString();
        } catch (Throwable ignored) {
            return "";
        } finally {
            if (p != null) p.destroy();
        }
    }

    /** mode: 0 播放 / 1 停止 / 2 软重启并播放 / 3 状态 */
    private void doPreview(final int mode) {
        if (busy) return;
        busy = true;
        final String key = KEYS[theme];
        final String[] label = {"正在临时播放 " + key + "…", "正在停止动画…", "正在播放并软重启…", "读取状态…"};
        liveState.setText(label[mode]);
        new Thread(new Runnable() {
            @Override public void run() {
                String cmd;
                if (mode == 3) {
                    cmd = "echo UID=$(id -u); echo PATH=$(getprop debug.bootanimation.path); "
                            + "echo SVC=$(getprop init.svc.bootanim); "
                            + "echo MOD=$([ -f /data/adb/modules/aurora_bootanim/bin/preview.sh ] && echo yes || echo no); "
                            + "echo GUARD=$([ -f /data/adb/aurora_bootanim/guard.state ] && cat /data/adb/aurora_bootanim/guard.state || echo 无)";
                } else if (mode == 1) {
                    cmd = "setprop service.bootanim.exit 1; setprop debug.bootanimation.path ''; echo stopped";
                } else {
                    String sfx = mode == 2 ? " --softreboot" : "";
                    cmd = "M=/data/adb/modules/aurora_bootanim; "
                            + "if [ -f \"$M/bin/preview.sh\" ]; then sh \"$M/bin/preview.sh\"" + sfx + " '" + key + "' 5; "
                            + "else Z=/sdcard/Download/bootanimation-" + key + ".zip; "
                            + "if [ -f \"$Z\" ]; then cp -f \"$Z\" /data/local/aurora_bootanim_preview.zip; "
                            + "chmod 644 /data/local/aurora_bootanim_preview.zip; "
                            + "setprop service.bootanim.exit 1; "
                            + "setprop debug.bootanimation.path /data/local/aurora_bootanim_preview.zip; "
                            + "setprop ctl.start bootanim; sleep 5; setprop service.bootanim.exit 1; "
                            + "setprop debug.bootanimation.path ''; echo played_from_download; "
                            + "else echo NO_ZIP:请把 bootanimation-" + key + ".zip 放到 /sdcard/Download/ 或先刷模块; fi; fi";
                    if (mode == 2) cmd += "; setprop ctl.restart zygote";
                }
                final String out = execSu(cmd);
                ui.post(new Runnable() {
                    @Override public void run() {
                        busy = false;
                        String s = out.trim();
                        if (s.isEmpty()) s = "未获得 root shell（临时授权即可，无需刷模块）";
                        if (mode == 3) {
                            s = s.replace("UID=", "root 身份：").replace("PATH=", "调试动画路径：")
                                 .replace("SVC=", "bootanim 服务：").replace("MOD=", "模块脚本：")
                                 .replace("GUARD=", "守护心跳：");
                        }
                        liveState.setText(s);
                        Toast.makeText(MainActivity.this, "已执行", Toast.LENGTH_SHORT).show();
                    }
                });
            }
        }).start();
    }

    private int dp(float v) { return (int) (v * dens + 0.5f); }

    /** 25fps 的纯 Canvas 预览，只在窗口可见时循环。 */
    static final class PreviewView extends View {
        private final Handler h = new Handler(Looper.getMainLooper());
        private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint txt = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float d;
        private float t = 0f;
        private int theme = 0;
        private boolean running = false;

        PreviewView(Context c) { super(c); d = c.getResources().getDisplayMetrics().density; txt.setTextAlign(Paint.Align.CENTER); txt.setTextSize(30f); }

        void setTheme(int v) { theme = v; t = 0f; invalidate(); }

        private final Runnable tick = new Runnable() {
            @Override public void run() {
                if (!running) return;
                t += 0.045f;
                if (t > 1f) t -= 1f;
                invalidate();
                h.postDelayed(this, 40L);
            }
        };

        @Override protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            running = true;
            h.post(tick);
        }

        @Override protected void onDetachedFromWindow() {
            running = false;
            h.removeCallbacks(tick);
            super.onDetachedFromWindow();
        }

        @Override protected void onDraw(Canvas cv) {
            super.onDraw(cv);
            int w = getWidth(), ht = getHeight();
            float p = (float) (t * Math.PI * 2);
            int top, bot;
            if (theme == 0) { top = 0xFF0B182A; bot = 0xFF040C16; }
            else if (theme == 1) { top = 0xFF12060C; bot = 0xFF030206; }
            else if (theme == 3) { top = 0xFF160B2E; bot = 0xFF050418; }
            else { top = 0xFF080E14; bot = 0xFF03060A; }
            LinearGradient g = new LinearGradient(0, 0, 0, ht, top, bot, Shader.TileMode.CLAMP);
            fill.setShader(g);
            cv.drawRect(0, 0, w, ht, fill);
            fill.setShader(null);

            float cx = w / 2f, cy = ht * 0.44f;
            line.setStyle(Paint.Style.STROKE);

            if (theme == 0) {
                for (int k = 0; k < 2; k++) {
                    Path path = new Path();
                    for (int x = 0; x <= w; x += 4) {
                        float y = cy - ht * 0.06f
                                + (float) Math.sin(x / (double) w * 4.2 + p + k * 1.7) * (k == 0 ? 26 : 20) * d;
                        if (x == 0) path.moveTo(x, y); else path.lineTo(x, y);
                    }
                    line.setColor(k == 0 ? 0xFF5AF0BE : 0xFF6EBEFF);
                    line.setStrokeWidth(2.2f * d);
                    cv.drawPath(path, line);
                }
                float r = (10 + 4 * (float) Math.sin(p)) * d;
                Path dia = new Path();
                dia.moveTo(cx, cy - r * 1.6f); dia.lineTo(cx + r, cy);
                dia.lineTo(cx, cy + r * 1.6f); dia.lineTo(cx - r, cy); dia.close();
                line.setColor(0xFF96FFE1); line.setStrokeWidth(2f * d);
                cv.drawPath(dia, line);
                fill.setStyle(Paint.Style.FILL); fill.setColor(0xFF96FFE1);
                for (int i = 0; i < 14; i++) {
                    double a = p * 0.4 + i * 1.37;
                    float sx = (float) (0.5 + 0.42 * Math.cos(a)) * w;
                    float sy = (float) (0.5 + 0.4 * Math.sin(a * 1.3)) * ht;
                    cv.drawCircle(sx, sy, 1.6f * d, fill);
                }
                txt.setColor(0xFF96E6D7);
                cv.drawText("A U R O R A", cx, ht - 42f * d, txt);
            } else if (theme == 1) {
                double beat = Math.pow(Math.max(0, Math.sin(p)), 6) + 0.35 * Math.pow(Math.max(0, Math.sin(p - 0.7)), 6);
                float r = (24 + 7 * (float) beat) * d;
                for (int i = 3; i >= 1; i--) {
                    line.setColor(Color.argb(210, (int) (120 + 40 * beat), 30, 60));
                    line.setStrokeWidth(2f * d);
                    cv.drawCircle(cx, cy, r * i / 2f, line);
                }
                fill.setStyle(Paint.Style.FILL); fill.setColor(0xFF060308);
                cv.drawCircle(cx, cy, r / 2f, fill);
                line.setColor(0xFFDC465F); cv.drawCircle(cx, cy, r / 2f, line);
                for (int i = 0; i < 22; i++) {
                    double a = i * 2.399;
                    float sx = (float) (0.5 + 0.48 * Math.cos(a + p * 0.12)) * w;
                    float sy = (float) (((i / 22.0 + t * 0.6) % 1.0) * ht);
                    line.setColor(0xFF963C4B); line.setStrokeWidth(1.2f * d);
                    cv.drawLine(sx, sy, sx - 2 * d, sy + 9 * d, line);
                }
                line.setColor(0xFFEB5069); line.setStrokeWidth(2f * d);
                Path cr = new Path();
                cr.moveTo(cx - 3 * d, cy - 34 * d); cr.lineTo(cx + 2 * d, cy - 12 * d);
                cr.lineTo(cx - 2 * d, cy + 8 * d); cr.lineTo(cx + 3 * d, cy + 32 * d);
                cv.drawPath(cr, line);
                txt.setColor(0xFFBE6E7D);
                cv.drawText("K S U Y U", cx, ht - 42f * d, txt);
            } else if (theme == 2) {
                float r = (42 + 3 * (float) Math.sin(p)) * d;
                line.setColor(0xFF78EBC8); line.setStrokeWidth(2f * d);
                cv.drawArc(cx - r, cy - r, cx + r, cy + r, -90, 270, false, line);
                line.setColor(0xFF5A96BE); line.setStrokeWidth(1f * d);
                cv.drawArc(cx - r - 12 * d, cy - r - 12 * d, cx + r + 12 * d, cy + r + 12 * d,
                        90, 260, false, line);
                fill.setStyle(Paint.Style.FILL); fill.setColor(0xFFC8FAEB);
                cv.drawCircle(cx, cy, 3 * d, fill);
                txt.setColor(0xFF8CC8BE);
                cv.drawText("AURORA  BOOT", cx, ht - 42f * d, txt);
            } else {
                // 星云涡旋：三条对数螺旋臂（旋转相位 2π 整数倍，无缝）
                float maxR = Math.min(w, ht) * 0.42f;
                for (int arm = 0; arm < 3; arm++) {
                    Path path = new Path();
                    for (int i = 0; i <= 70; i++) {
                        float u = i / 70f;
                        double a = arm * Math.PI * 2 / 3 + p * 0.5 + u * 4.6;
                        float rr = 6 * d + u * maxR;
                        float sx = cx + (float) Math.cos(a) * rr;
                        float sy = cy + (float) Math.sin(a) * rr * 0.82f;
                        if (i == 0) path.moveTo(sx, sy); else path.lineTo(sx, sy);
                    }
                    line.setColor(arm == 0 ? 0xFFB96BE8 : (arm == 1 ? 0xFF5C7BE8 : 0xFF42CFC0));
                    line.setStrokeWidth(2.4f * d);
                    cv.drawPath(path, line);
                }
                // 涡旋吸积环 + 核心
                for (int k = 0; k < 3; k++) {
                    float rr = (18 + 14 * k + 3 * (float) Math.sin(p + k)) * d;
                    line.setColor(Color.argb(150 - k * 30, 150, 120, 230));
                    line.setStrokeWidth(1.4f * d);
                    cv.drawOval(cx - rr, cy - rr * 0.82f, cx + rr, cy + rr * 0.82f, line);
                }
                fill.setStyle(Paint.Style.FILL);
                for (int i = 0; i < 46; i++) {
                    double a = i * 2.399963 + p * 0.25;
                    float rr = (float) (0.18 + 0.42 * ((i % 7) / 7.0)) * maxR;
                    float sx = cx + (float) Math.cos(a) * rr;
                    float sy = cy + (float) Math.sin(a) * rr * 0.82f;
                    float br = 0.45f + 0.55f * (float) Math.abs(Math.sin(p * 2 + i));
                    fill.setColor(Color.argb((int) (200 * br), 190, 170, 255));
                    cv.drawCircle(sx, sy, (1.1f + (i % 3) * 0.5f) * d, fill);
                }
                fill.setColor(0xFFEAD9FF);
                cv.drawCircle(cx, cy, 3.5f * d, fill);
                txt.setColor(0xFFB79BE8);
                cv.drawText("N E B U L A", cx, ht - 42f * d, txt);
            }
        }
    }
}
