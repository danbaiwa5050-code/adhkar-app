#!/bin/bash
# Adhkar app: build helper. Run from the repository root by build-android.yml.
# Usage: bash setup-android.sh web     (before "cap add android")
#        bash setup-android.sh native  (after "cap sync android")
case "$1" in
qfont)
cat > copy-qfont.js <<'EOF'
const fs = require('fs'), path = require('path');
const dir = path.join('node_modules', '@fontsource', 'amiri-quran');
const out = path.join('www', 'fonts', 'amiri-quran');
fs.mkdirSync(out, { recursive: true });
for (const f of fs.readdirSync(path.join(dir, 'files'))) {
  if (f.endsWith('.woff2') && !f.includes('italic')) fs.copyFileSync(path.join(dir, 'files', f), path.join(out, f));
}
let css = fs.readFileSync(path.join(dir, '400.css'), 'utf8');
css = css.replace(/url\(\.\/files\//g, 'url(amiri-quran/').replace(/,\s*url\([^)]*\.woff\)\s*format\("woff"\)/g, '');
fs.appendFileSync(path.join('www', 'fonts', 'fonts.css'), '\n' + css + '\n');
console.log('quran font ready');
EOF
node copy-qfont.js
;;
split)
python3 - <<'PY'
import re
p = 'www/index.html'
s = open(p, encoding='utf8').read()
found = []
for sid, fn in (('qd-src', 'qd.json'), ('qw-src', 'qw.json'), ('qv-src', 'qv.json')):
    m = re.search(r'<script type="text/plain" id="%s">(.*?)</script>' % sid, s, re.S)
    if not m or len(m.group(1)) < 1000:
        raise SystemExit('data block %s not found, leaving page unchanged' % sid)
    found.append((sid, fn, m))
for sid, fn, m in found:
    open('www/' + fn, 'w', encoding='utf8').write(m.group(1))
    s = s.replace(m.group(0), '<script type="text/plain" id="%s" data-src="%s"></script>' % (sid, fn))
open(p, 'w', encoding='utf8').write(s)
print('index.html now', len(s), 'chars')
PY
ls -l www
;;
widget)
pkg=android/app/src/main/java/com/amadu/adhkar
res=android/app/src/main/res
mkdir -p $pkg $res/layout $res/xml $res/drawable
cat > $pkg/AdhkarWidget.java <<'EOF'
package com.amadu.adhkar;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

public class AdhkarWidget extends AppWidgetProvider {
    private static final String TICK = "com.amadu.adhkar.WIDGET_TICK";

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) {
            manager.updateAppWidget(id, build(context));
        }
        schedule(context);
    }

    @Override
    public void onEnabled(Context context) {
        super.onEnabled(context);
        schedule(context);
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (intent != null && TICK.equals(intent.getAction())) {
            AppWidgetManager manager = AppWidgetManager.getInstance(context);
            int[] ids = manager.getAppWidgetIds(new ComponentName(context, AdhkarWidget.class));
            for (int id : ids) {
                manager.updateAppWidget(id, build(context));
            }
            schedule(context);
        }
    }

    private static JSONObject load(Context context) {
        try {
            SharedPreferences sp = context.getSharedPreferences("CapacitorStorage", Context.MODE_PRIVATE);
            String raw = sp.getString("widget", null);
            if (raw == null) return null;
            return new JSONObject(raw);
        } catch (Exception e) {
            return null;
        }
    }

    private static long nextPrayerTime(JSONObject j, long now) {
        try {
            JSONArray times = j.getJSONArray("times");
            for (int i = 0; i < times.length(); i++) {
                long t = times.getJSONObject(i).getLong("t");
                if (t > now) return t;
            }
        } catch (Exception e) {
            // ignore
        }
        return -1;
    }

    private static void schedule(Context context) {
        try {
            long now = System.currentTimeMillis();
            long at = now + 10L * 60L * 1000L;
            JSONObject j = load(context);
            if (j == null) {
                at = now + 60L * 1000L;
            } else {
                long t = nextPrayerTime(j, now);
                if (t > 0 && t + 2000L < at) at = t + 2000L;
            }
            Intent i = new Intent(context, AdhkarWidget.class);
            i.setAction(TICK);
            PendingIntent pi = PendingIntent.getBroadcast(context, 0, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            if (am != null) am.setAndAllowWhileIdle(AlarmManager.RTC, at, pi);
        } catch (Exception e) {
            // ignore
        }
    }

    private static RemoteViews build(Context context) {
        RemoteViews v = new RemoteViews(context.getPackageName(), R.layout.adhkar_widget);
        try {
            Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            if (launch != null) {
                PendingIntent open = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setOnClickPendingIntent(R.id.w_root, open);
            }
        } catch (Exception e) {
            // ignore
        }
        JSONObject j = load(context);
        if (j == null) {
            v.setTextViewText(R.id.w_city, "Adhkar");
            v.setTextViewText(R.id.w_name, "Open the app once");
            v.setTextViewText(R.id.w_time, "");
            v.setTextViewText(R.id.w_left, "");
            v.setTextViewText(R.id.w_date, "");
            v.setViewVisibility(R.id.w_dua_box, View.GONE);
            return v;
        }
        try {
            long now = System.currentTimeMillis();
            v.setTextViewText(R.id.w_city, "Adhkar · " + j.optString("city", ""));
            JSONArray times = j.getJSONArray("times");
            JSONObject next = null;
            for (int i = 0; i < times.length(); i++) {
                JSONObject o = times.getJSONObject(i);
                if (o.getLong("t") > now) {
                    next = o;
                    break;
                }
            }
            if (next != null) {
                long t = next.getLong("t");
                SimpleDateFormat f = new SimpleDateFormat("h:mm a", Locale.US);
                long mins = (t - now) / 60000L;
                long h = mins / 60L;
                long m = mins % 60L;
                String left = j.optString("inw", "in") + " " + (h > 0 ? h + " " + j.optString("hw", "h") + " " : "") + m + " " + j.optString("mw", "min");
                v.setTextViewText(R.id.w_name, next.optString("n", ""));
                v.setTextViewText(R.id.w_time, f.format(new Date(t)));
                v.setTextViewText(R.id.w_left, j.optString("next", "Next prayer") + " · " + left);
            } else {
                v.setTextViewText(R.id.w_name, "Open the app");
                v.setTextViewText(R.id.w_time, "");
                v.setTextViewText(R.id.w_left, "");
            }
            JSONArray days = j.getJSONArray("days");
            JSONObject day = null;
            for (int i = 0; i < days.length(); i++) {
                JSONObject d = days.getJSONObject(i);
                if (d.getLong("s") <= now) day = d;
            }
            if (day != null) {
                v.setTextViewText(R.id.w_date, day.optString("g", "") + " · " + day.optString("h", ""));
                v.setTextViewText(R.id.w_ar, day.optString("ar", ""));
                v.setTextViewText(R.id.w_tr, day.optString("tr", ""));
                v.setTextViewText(R.id.w_when, day.optString("w", ""));
            }
            boolean show = j.optBoolean("showDua", true) && day != null;
            v.setViewVisibility(R.id.w_dua_box, show ? View.VISIBLE : View.GONE);
        } catch (Exception e) {
            v.setTextViewText(R.id.w_name, "Open the app");
        }
        return v;
    }
}
EOF
cat > $res/layout/adhkar_widget.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/w_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:padding="14dp"
    android:background="@drawable/widget_bg">

    <TextView
        android:id="@+id/w_city"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:textColor="#CFE9DF"
        android:textSize="12sp"
        android:maxLines="1" />

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:orientation="horizontal"
        android:gravity="center_vertical">

        <TextView
            android:id="@+id/w_name"
            android:layout_width="0dp"
            android:layout_height="wrap_content"
            android:layout_weight="1"
            android:textColor="#FFFFFF"
            android:textSize="22sp"
            android:textStyle="bold"
            android:maxLines="1" />

        <TextView
            android:id="@+id/w_time"
            android:layout_width="wrap_content"
            android:layout_height="wrap_content"
            android:textColor="#F4D98C"
            android:textSize="22sp"
            android:textStyle="bold"
            android:maxLines="1" />
    </LinearLayout>

    <TextView
        android:id="@+id/w_left"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:textColor="#E3F2EC"
        android:textSize="13sp"
        android:maxLines="1" />

    <TextView
        android:id="@+id/w_date"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:textColor="#B9D9CE"
        android:textSize="12sp"
        android:maxLines="1" />

    <LinearLayout
        android:id="@+id/w_dua_box"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:layout_marginTop="8dp"
        android:orientation="vertical">

        <TextView
            android:id="@+id/w_when"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:textColor="#F4D98C"
            android:textSize="12sp"
            android:textStyle="bold"
            android:maxLines="1"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/w_ar"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:textColor="#FFFFFF"
            android:textSize="18sp"
            android:gravity="end"
            android:maxLines="2"
            android:ellipsize="end" />

        <TextView
            android:id="@+id/w_tr"
            android:layout_width="match_parent"
            android:layout_height="wrap_content"
            android:layout_marginTop="2dp"
            android:textColor="#D4EBE2"
            android:textSize="12sp"
            android:maxLines="2"
            android:ellipsize="end" />
    </LinearLayout>
</LinearLayout>
EOF
cat > $res/xml/adhkar_widget_info.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="250dp"
    android:minHeight="110dp"
    android:updatePeriodMillis="1800000"
    android:initialLayout="@layout/adhkar_widget"
    android:resizeMode="horizontal|vertical"
    android:widgetCategory="home_screen" />
EOF
cat > $res/drawable/widget_bg.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <solid android:color="#0B5F4D" />
    <corners android:radius="22dp" />
</shape>
EOF
;;
keep)
pkg=android/app/src/main/java/com/amadu/adhkar
mkdir -p $pkg
cat > $pkg/ScreenAwakePlugin.java <<'EOF'
package com.amadu.adhkar;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;
import android.view.WindowManager;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

@CapacitorPlugin(name = "ScreenAwake")
public class ScreenAwakePlugin extends Plugin {
    @PluginMethod
    public void on(final PluginCall call) {
        getActivity().runOnUiThread(new Runnable() {
            @Override
            public void run() {
                getActivity().getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            }
        });
        call.resolve();
    }

    @PluginMethod
    public void off(final PluginCall call) {
        getActivity().runOnUiThread(new Runnable() {
            @Override
            public void run() {
                getActivity().getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            }
        });
        call.resolve();
    }

    private void launch(Intent i) {
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        getContext().startActivity(i);
    }

    private void openDetails() {
        try {
            Intent i = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS);
            i.setData(Uri.parse("package:" + getContext().getPackageName()));
            launch(i);
        } catch (Exception e) {
        }
    }

    @PluginMethod
    public void refreshWidget(PluginCall call) {
        try {
            Intent i = new Intent();
            i.setClassName(getContext().getPackageName(), "com.amadu.adhkar.AdhkarWidget");
            i.setAction("com.amadu.adhkar.WIDGET_TICK");
            getContext().sendBroadcast(i);
        } catch (Exception e) {
        }
        call.resolve();
    }

    @PluginMethod
    public void batteryStatus(PluginCall call) {
        boolean ok = true;
        try {
            if (Build.VERSION.SDK_INT >= 23) {
                PowerManager pm = (PowerManager) getContext().getSystemService(Context.POWER_SERVICE);
                ok = pm.isIgnoringBatteryOptimizations(getContext().getPackageName());
            }
        } catch (Exception e) {
            ok = true;
        }
        JSObject o = new JSObject();
        o.put("unrestricted", ok);
        call.resolve(o);
    }

    @PluginMethod
    public void openBatterySettings(PluginCall call) {
        try {
            Intent i = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            i.setData(Uri.parse("package:" + getContext().getPackageName()));
            launch(i);
        } catch (Exception e) {
            try {
                launch(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
            } catch (Exception e2) {
                openDetails();
            }
        }
        call.resolve();
    }

    @PluginMethod
    public void openNotificationSettings(PluginCall call) {
        try {
            Intent i = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
            i.putExtra(Settings.EXTRA_APP_PACKAGE, getContext().getPackageName());
            launch(i);
        } catch (Exception e) {
            openDetails();
        }
        call.resolve();
    }
}
EOF
cat > $pkg/MainActivity.java <<'EOF'
package com.amadu.adhkar;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(ScreenAwakePlugin.class);
        super.onCreate(savedInstanceState);
    }
}
EOF
ls -l $pkg
;;
perms)
f=android/app/src/main/AndroidManifest.xml
sed -i 's#</manifest>#    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>\n    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <uses-permission android:name="android.permission.VIBRATE"/>\n    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>\n    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>\n    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>\n</manifest>#' $f
sed -i 's#</application>#        <receiver android:name="com.amadu.adhkar.AdhkarWidget" android:exported="true" android:label="Adhkar Prayer and Dua">\n            <intent-filter>\n                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />\n            </intent-filter>\n            <meta-data android:name="android.appwidget.provider" android:resource="@xml/adhkar_widget_info" />\n        </receiver>\n    </application>#' $f
grep -c AdhkarWidget $f
tail -16 $f
;;
v2fonts)
rm -rf tmpv2 www/fonts/v2
mkdir -p tmpv2/x www/fonts/v2
tag=$(gh release list --repo "$GITHUB_REPOSITORY" --limit 100 --json tagName -q '.[].tagName' | grep -i -x 'fonts' | head -1 || true)
if [ -z "$tag" ]; then echo "no release tagged fonts was found"; exit 1; fi
echo "using release: $tag"
gh release download "$tag" --repo "$GITHUB_REPOSITORY" --pattern '*.zip' --dir tmpv2
for z in tmpv2/*.zip; do unzip -q -o "$z" -d tmpv2/x; done
for round in 1 2 3; do
  find tmpv2/x -type f \( -iname '*.zip' -o -iname '*.tar.bz2' -o -iname '*.tbz2' -o -iname '*.tar.gz' -o -iname '*.tgz' -o -iname '*.tar' -o -iname '*.bz2' \) | while IFS= read -r a; do
    d=$(dirname "$a")
    case "${a,,}" in
      *.zip) unzip -q -o "$a" -d "$d" ;;
      *.tar.bz2|*.tbz2) tar -xjf "$a" -C "$d" ;;
      *.tar.gz|*.tgz) tar -xzf "$a" -C "$d" ;;
      *.tar) tar -xf "$a" -C "$d" ;;
      *.bz2) bunzip2 -kf "$a" ;;
    esac
    rm -f "$a"
  done
done
echo "files after unpacking (first 8):"
find tmpv2/x -type f | head -8
n=0
while IFS= read -r f; do
  num=$(basename "$f" | sed 's/\.[^.]*$//; s/[^0-9]//g')
  [ -n "$num" ] || continue
  num=$((10#$num))
  cp "$f" "www/fonts/v2/p$num.woff2"
  n=$((n+1))
done < <(find tmpv2/x -type f -iname 'p[0-9]*.woff2')
echo "page fonts found: $n"
if [ "$(ls www/fonts/v2 | wc -l)" -lt 604 ]; then
  rm -rf www/fonts/v2 tmpv2
  echo "Not all 604 page fonts were found, so the V2 style stays off"
  exit 1
fi
rm -rf tmpv2
du -sh www/fonts/v2
;;
icon)
set -e
R=android/app/src/main/res
T=$(mktemp -d)
echo 'iVBORw0KGgoAAAANSUhEUgAAAUQAAAFECAMAAABoNLf0AAAAwFBMVEXcs1jo02z25Kr77szgtlPgtlT/89P14q7126f+89Try3b14qvetFPqyXL/9NX/AADgw3t/f3//s7O/v3/nsDq/vz+5fzmtra3/fxWqVVW0gyK/jy3KlizMzDN/fwB//3//AP8AAAD25LD+9NbqyHDiuVjNqVjw0Xvesk7kvmHWtm7///7pxWzx1o21hiX//3/sx2vkyoz/f3/u2qf//7D//wDm46v/4sfpx2//qlXqyHH//uKqqlXtwlvQrmD1vnbd/KEfAAAAQHRSTlMaGevtWpkhWiBbaaHTsKIB9wIDBAQEBAMCA1mA/wUCAgEA/v7+/v7+/f7/Ac39/gIU/wL/AwELCZEDUP8D//8Jj078cwAADsxJREFUeNrtnYl64rgShW22kAAhCz09d2buosSEBOOxMbgbCAnv/1a3SjJm8yLCNIntUzMdwAF/8U8dlVSSS4aAnWwGEAAiIAIiDBABERABEQaIgAiIgAgDREAERECEASIgAiIgwgAREAEREGGACIiACANEQAREQIQBIiACIiDCABEQAREQYYAIiIAIiDBABERABEQYIAIiIAIiDBABERBhgAiIgAiIsBxADNypa3pe0zSbnmeupm4AiMcCXHX3D3ZX8y8N8utADPy5Hz41F4uryBYLMzzsL/0AENPMlT+b5tWsM7KswWDgOJWKQ4+WZY06s4Xpbb1t30wTEInNUgiPAI4kPUluYwOJcjS7YpDzQ4x+d7Ho+iWH6NrsTJ2bQ3x7LAkku5xNwEjXEba56HToxxqp/GXJILpTcsKrDhO0NKwTNpFGRNHuepblde2IoVE2T+yuyAmvQh/UoMjKnpmGWFgdL6To0QtrIbyQodcZmcIuEcTAZR0rJxxkMZQNY2dGdrXyKPiMPLFSap4NBjOl55WQv3FL5IkkZLPlsBcOBoNMfhSh11HY8GaWpDjleB0SdfmE/NyaBUFZIHbvScg3a4QpFDmgLLyl+pA7Xxn3XWGMFEWfPHDBfrygJ75YqcO2XxKIS+WGIcJkLQ+YoNL+3LWDbvhh6XIjgxU9Y4gz1vIabVnkTCrshAhTtExOKAma+2MVP6ToCdtTbzXt8NBK+OWIzrYrzErEMEnLg8FoQX/gfBXEtaehdDk2sy0irGY5uji3QlxxSE7X8mB0RTz8BL+6X0ObqU/P1gzvyzFimQqjtZHyIEnJM0+ktW5rRY/U+0efpOVPgkjNYWsLYTxFUjKFiiD9u/BGux9SnZ4yQJTN4QZhvJYH5Ia3qU7lL6lVMDo7Q8IVHVr6JYDYFAvHsdK1PKAwkdpP8TntQxmw2Y4rtusGj1uWq9uCQzSpb5yl5QGNftPc0OXY4S1me2J+sax+u17jS5r7RYY4FxdOlpaZ4bKb/lUsOPW4x/Cl3++/sT/WjEJ7Io30BplapvAwTzvJ6qpzmPF5eZEQ2d76/fNyPC9EfzumJGm5Y6QzFEYMxBcrYlhwiDQwu4n8MFHLGX6onDFOzorgW7Hl3HVFR0fLrk4yfDewvPAPAlj8wDKlsV5WH9syxXeddmG128V5WXdx+HqWveJ2cf4lzK2UQ0IfeyGWuu0rd7ZXnTAuS4ods+id7W7QrGSOl2fiPjjCs9WwT8XlUgz77sTMyRwvm4F9RKhXybC2DClv7RIkIO45+ZWR+6IG0T3ihGHuq27JqFwvfirsdtnsZOWxScz2EcPHNbSa6h3Wip+UdTeR2Uru3bjusVrm6QEFsQzTA94ga06KIvPqiJTkZqKK9fxWL/5E1b2IxJw8q2e6XV0/DLxoynQpajTOe6vRk2j2KnALCNEMzEHm/PJC34G6wUz54ZSFbbT7/bbBIp4qXyzm5P0yHO+lzC8PRsf08NytZSRLUX8jNS8LvozE3bSIycscFkfEA1uYmwVN/+b4XKOHYi9oug1Ds5XaIh4XVLeX1hn9Z6P4S+vMrLUi3Ec8qnu3u8izXi/8Ik/qI2au+6Kw0vvo+f1urVb45cYqrFipLeLItE/wH8Mo+sJ3jgJO1hrO2aekX/ID0ZNhJWMZ8bkDas4gBrSg2LGyKK6EAMS0FtHMXtHe6QJiVv4m856AK3ELiKlynmVD1J9aKWlg+e8o+/4U89zZq3xBtHWaRMsTPiCmD1cy1TzKdQ/n10Oci1k2xM6tCAAx2VY85suCSDNUgJh6H+5IB+IS/cT0GaWBBkQTENOaRI3gTBA9QBQp62UWGjcxA2JGXLnSggg5i/SbBSwEllMhXmlBRBdHpGZkNSB2luhsp3uik90o0loGDPtOhYgszulyZohzQDwRIpKyp3dxeHoAgSWts60xYsFE1T8CkVLbXUBMS0Do2CLP033Gr78ncqQTnmefcOdEbiB2/bkWxNMWNJVgemCgp+ceIIrEhOJMB2Kus2HnmDLViiyjHE89G2dYFGZpxmdATLblSM8VIec002oUj7oZqHQQfa3RMxcfMOddQDxtzMKu+DsgJi4L0+spUn7bdQFRfHyuSlo9p5MEZ4D4XVvPlpHPbs45ovN3zZHfC9+pfAuICfcPXOm6Yj34FgBivHmWnidaVi2Pky3nulVXT89Ue87IYZf7XDeN6zkiURzlMLicq3xB5tDvRZZAJIptI3dz0GcrpKGhZWl9q547isa5yvHONLSsSppaNwZVuAPEA/tfeod7rWWu4Ue+SIpedgHx2AT3y9pkxSqrb2RUKi8nxNul2dHQckSxJnLU1Tlj6b+Fhpb7UYViCi+2D4ji4P40LS2HZrXJGY8ZAwZBCSB2A2+kpeWoWjY5o76m6Y1Gr/g7SPpxETpWyxHGGqHxNfI6/+G6TFQbOij+NpzTuAgdq+UIY5urZpvpqg6+kQf2au2avyzDXqaHXe4kLW+csR0WHw8SNzTmq6i1+5+YFj8rxCBYdXS1vOWNYRn8rkv7Owebc/lL1WD2anUqoFg3Pm+x7XnrQ9l7GyKlannbHYljOJ725z3D6K3L4s8NIvj8JotQBmXZmnguDH0t7xqD3K4JRi8Y4HO/T/+ePzVpYZx938jFMVoO7Tn0yOd2PbL2M+8ZQgSZ4+cmxM9e7m0uakdpeQsk03pbW8hPMnyufW7yzPiEzdJqyg2P0bJyxuc4e2KGvbLteU9bzo3kdIqmlrc5xkAMCxuXDCI1X8bIOk7LfRU+EhguRfkgcmn2Trg1l7aWYxk+yf6hIcoIkbMFNbmplL4jxjSJTzIsf4GlZJ+1NfHvsjb7xwGqng13sQNRVogioG53XY9ikpZJyr2vMS/4qdu162KMi8uyNfwia04+s1H+jbIvfevtI3G5L7M7vwlReoisRa+ejjFWy33lhnMBiDIbyJruW0eFFXrJCP1AAKKy7opTqjwm1ovLfSVk8U0IAYibAGNSyrtWj8N4oGV2QkY4XwpAFHubJckM/zZHlbLZDsryqMpxB35p552jfrY9pf/YplN+7toyX03B2pB5frm18MYPI6yclF0ebvXatX33bjql/5XduXahIRK3u2nMJUqmS1n8zyNh19vtfpg7VJ7YplRszZC/7/k7/Oh7cOPOdz89K0rjXM4XvfjZaFxG1iBbb38RuE17k/mPbDMn4LvrgGy7dxG8JttFZM3mj80Q/UxueYY7quyGuiKCd319Xa0+7lq1Wr2+vmz8vAuRuN8OIu+3b3N306Hx75ry8e5H86LVqlQqD7tWqbRaLYKp+DWnbt4hBjZfSkPyk8heXx8PTB2rEskGv/tu6rrzb72eaRhmr7fDj76SO3bce+Yn4e0TVBTlA5P8wbx/OUbjlzaB/KD4xcE7gMkgLxtKr7EZNHn0xwUDjKN3QFORVB/t5hOiIqgHcOOU7JHsPgc7BU256Iv0wIoOwcgrK62LH+KXLnf8lXKWBI83Qn59+XPfG3mf+x8XrYePWeiPeYMYNK4fXx8/aq/V64ZsEdTJbplns3WEBx4qu9UM8ueJPx9PsldyRwrYHGps8qIpOeHHEUr7IUoHUQZsah1t32cdnwiwxBBJ1Zcs6ovKP8CwtBC513P5T3hhqSE+Pg7//vsJEE9sFp8A8XQDREAExK8KsfowmYzJKkNplbEzeaieAnHiOGNruLabm/HYoVMWFGKV8I35Ot/f3582Rq/44JhQVo+DOJk445vh8CnO3oc34wOUeYco+cmre0o0JlnVhTghfinnCs9ojZ3CQJys/UV63Xg8Ydu4E0v7PXSgofOQDdEZbxxQnpAUHBo9Z21vfTNOQSAO11eb2PxV2VPfQ867/rgPkd4ZAboZT5IayvEa5bAgEB3i50yqWd1qlqi67vFDEkTHGoY+O04IH/skx0VpEylm6KUW2SPfqeEcVqpxECch5EQPjIk+5ewnTsgf358mrzEQxxKhg862hj2QDB/iPNEZPt046Gzrph2q8W3iZIIRC4Z9gAiIRYT4+qo5pQ+IsTHjQQ77KNciR3/V0yFO5HAvND5vgSFWZdpAJXK2xtKcD5s8fAwiwZNn2M3gcEosZkCTd4hVOThOzLuoxES8VyZAlHmwjCTOzS7IfEOsqqzL+9pPQtlFudmND8Ukw+IgTnYAqmSsJc96c7PrmENrUqQsDuOTaeywI72OK9V1tjZkfDPJgridCJNN4OQgW7uVLBsWBuJ7QsZ1e6znVMK87U4SZx+is86E8VeSEW4sPmFRIFaz82DrHE5l+CSTOJN4iI5+IizU/bgocj5miV11omL35DEpi/M0HE/Q2dZI4rwnQhx+PI1TsmFfdZIg5/EYIxaMnQEREAEREAEREAEREAEREAEREAEREAEREAGxPBCTC2l8DGJF+2AhIDIqWb7lOqyHE5bHCcu8JJFMhsj376ryLWFBHFUfpxWWeTm4vTfvEGV9jHXJlhhjoNfVWJDxEFV9jItmAhibK5bsV9zIMUTmwoVaQn6qUJgva4W5smBYVL5pXTznNRuiLHkjPyTrg9GpXHXKW9fmA+pX7Jit/EOUHtgI/3q7YdsJnuhObQXZtfc9chciy5QqtNjqfNNpQv062502p6FPNtdFdPIJkWthNMK6SnZm1S7pnlEpmNc4iJWoNAs7XVZxEdv9/j0sdSWrcOQRok1lMBpSv8d8KnCZ5M/GdRzEVtPgEx5XJsie0k5hVBar8jOPxYW4glrjI1XjZIW2xqW6+SWESJKUdZaaHzhhVzaS30UuKzSRiD/8SdaqVLWEyDrmw9/ts/8peSmHmlSvjdzxWkFsNTnmCGzDeTxFbk0v2n/91WaEdwJ7mX4QoxB//PnnH9TnCwQgFtu+PMTfyAARnggDREAERECEASIgAiIgwgAREAEREIEAEAEREGGACIiACIgwQAREQAREGCACIiACIgwQAREQAREGiIAIiIAIA0RABEQYIAIiIAIiDBABERABEQaIgAiIgAgDREAERECEASIgAiIgwgAREAEREGGACIiACANEQAREQIQBIiACIiDCABEQv7j9HxIybWv9xcCnAAAAAElFTkSuQmCC' | base64 -d > $T/fg.png
echo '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' | base64 -d > $T/ic.png
echo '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' | base64 -d > $T/icr.png
for f in fg ic icr; do
  head -c 4 $T/$f.png | tail -c 3 | grep -q PNG
done
cat > $T/colors.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="zk_icon_bg">#0B5F4D</color>
</resources>
EOF
cat > $T/adaptive.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/zk_icon_bg"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
EOF
cat > $T/splash.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item>
        <color android:color="@color/zk_icon_bg"/>
    </item>
    <item android:gravity="center" android:width="220dp" android:height="220dp">
        <bitmap android:src="@mipmap/ic_launcher_foreground"/>
    </item>
</layer-list>
EOF
for d in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  mkdir -p $R/mipmap-$d
  cp $T/fg.png $R/mipmap-$d/ic_launcher_foreground.png
  cp $T/ic.png $R/mipmap-$d/ic_launcher.png
  cp $T/icr.png $R/mipmap-$d/ic_launcher_round.png
done
mkdir -p $R/mipmap-anydpi-v26 $R/values $R/drawable
cp $T/adaptive.xml $R/mipmap-anydpi-v26/ic_launcher.xml
cp $T/adaptive.xml $R/mipmap-anydpi-v26/ic_launcher_round.xml
cp $T/colors.xml $R/values/zk_icon.xml
find $R -name 'splash.png' -delete
cp $T/splash.xml $R/drawable/splash.xml
S=$R/values/styles.xml
if grep -q 'NoActionBarLaunch" parent="Theme.SplashScreen">' $S; then
  sed -i '/NoActionBarLaunch" parent="Theme.SplashScreen">/a\        <item name="windowSplashScreenBackground">@color/zk_icon_bg</item>' $S
fi
cat $S
ls $R/mipmap-xxhdpi $R/drawable
;;
web)
  bash -e "$0" qfont || echo "Quran font step skipped"
  bash -e "$0" split || echo "Quran data split skipped"
  bash -e "$0" v2fonts || echo "V2 page fonts skipped"
  ;;
native)
  bash -e "$0" widget
  bash -e "$0" keep
  bash -e "$0" perms
  bash -e "$0" icon || echo "Icon step skipped"
  ;;
*)
  echo "usage: setup-android.sh web|native"; exit 1
  ;;
esac
