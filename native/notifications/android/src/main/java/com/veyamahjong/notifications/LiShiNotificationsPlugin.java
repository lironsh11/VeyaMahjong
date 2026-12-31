package com.veyamahjong.notifications;

import android.Manifest;
import android.app.Activity;
import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;

import com.google.android.play.core.review.ReviewInfo;
import com.google.android.play.core.review.ReviewManager;
import com.google.android.play.core.review.ReviewManagerFactory;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;

import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Local notification scheduler for LiShi Mahjong.
 * Uses Android framework AlarmManager + NotificationManager + NotificationChannel only —
 * zero Firebase, Play Services, or AdMob dependencies.
 */
public class LiShiNotificationsPlugin extends GodotPlugin {
    private static final String PLUGIN_NAME = "LiShiNotifications";
    private static final String CHANNEL_ID = "lishi_reminders";
    private static final String PREFS = "lishi_notif_ids";
    private static final String KEY_IDS = "scheduled_ids";
    private static final int REQ_POST_NOTIFICATIONS = 4109;

    private final Godot godot;
    private final SignalInfo permissionResultSignal = new SignalInfo("permission_result", Boolean.class);

    public LiShiNotificationsPlugin(Godot godot) {
        super(godot);
        this.godot = godot;
    }

    @Override
    public String getPluginName() {
        return PLUGIN_NAME;
    }

    @Override
    public List<String> getPluginMethods() {
        return Arrays.asList("request_permission", "schedule", "cancel_all", "request_review");
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        return new HashSet<>(Arrays.asList(permissionResultSignal));
    }

    public void request_permission() {
        final Activity activity = getActivity();
        if (activity == null) {
            emitSignal(godot, getPluginName(), permissionResultSignal, false);
            return;
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            emitSignal(godot, getPluginName(), permissionResultSignal, true);
            return;
        }
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                == PackageManager.PERMISSION_GRANTED) {
            emitSignal(godot, getPluginName(), permissionResultSignal, true);
            return;
        }
        activity.runOnUiThread(() -> activity.requestPermissions(
                new String[]{Manifest.permission.POST_NOTIFICATIONS},
                REQ_POST_NOTIFICATIONS
        ));
    }

    @Override
    public void onMainRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode != REQ_POST_NOTIFICATIONS) {
            return;
        }
        boolean granted = grantResults != null
                && grantResults.length > 0
                && grantResults[0] == PackageManager.PERMISSION_GRANTED;
        emitSignal(godot, getPluginName(), permissionResultSignal, granted);
    }

    public void schedule(int id, String tag, int delaySec, String title, String body) {
        Activity activity = getActivity();
        if (activity == null || delaySec <= 0) {
            return;
        }
        Context ctx = activity.getApplicationContext();
        ensureChannel(ctx);

        Intent intent = new Intent(ctx, AlarmReceiver.class);
        intent.putExtra("id", id);
        intent.putExtra("tag", tag == null ? "" : tag);
        intent.putExtra("title", title == null ? "" : title);
        intent.putExtra("body", body == null ? "" : body);

        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        PendingIntent pi = PendingIntent.getBroadcast(ctx, id, intent, flags);
        AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
        if (am != null) {
            long triggerAt = System.currentTimeMillis() + (long) delaySec * 1000L;
            am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi);
            recordId(ctx, id);
        }
    }

    public void cancel_all() {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        Context ctx = activity.getApplicationContext();
        AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
        SharedPreferences prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        Set<String> ids = new HashSet<>(prefs.getStringSet(KEY_IDS, new HashSet<>()));
        int flags = PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE;
        for (String s : ids) {
            try {
                int id = Integer.parseInt(s);
                Intent intent = new Intent(ctx, AlarmReceiver.class);
                PendingIntent pi = PendingIntent.getBroadcast(ctx, id, intent, flags);
                if (pi != null && am != null) {
                    am.cancel(pi);
                    pi.cancel();
                }
            } catch (NumberFormatException ignored) {
            }
        }
        prefs.edit().remove(KEY_IDS).apply();
        NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm != null) {
            nm.cancelAll();
        }
    }

    public boolean request_review() {
        final Activity activity = getActivity();
        if (activity == null) {
            return false;
        }
        try {
            final ReviewManager manager = ReviewManagerFactory.create(activity.getApplicationContext());
            manager.requestReviewFlow().addOnCompleteListener(task -> {
                if (task.isSuccessful()) {
                    ReviewInfo info = task.getResult();
                    if (info != null && !activity.isFinishing() && !activity.isDestroyed()) {
                        manager.launchReviewFlow(activity, info);
                    }
                }
            });
            return true;
        } catch (Throwable ignored) {
            return false;
        }
    }

    private static void recordId(Context ctx, int id) {
        SharedPreferences prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        Set<String> ids = new HashSet<>(prefs.getStringSet(KEY_IDS, new HashSet<>()));
        ids.add(String.valueOf(id));
        prefs.edit().putStringSet(KEY_IDS, ids).apply();
    }

    private static void ensureChannel(Context ctx) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return;
        }
        NotificationManager nm = (NotificationManager) ctx.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null || nm.getNotificationChannel(CHANNEL_ID) != null) {
            return;
        }
        NotificationChannel ch = new NotificationChannel(
                CHANNEL_ID,
                "Daily Reminders",
                NotificationManager.IMPORTANCE_DEFAULT
        );
        nm.createNotificationChannel(ch);
    }

    public static final class AlarmReceiver extends BroadcastReceiver {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
                    && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                return;
            }
            ensureChannel(context);
            int id = intent.getIntExtra("id", 1001);
            String title = intent.getStringExtra("title");
            String body = intent.getStringExtra("body");
            Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            PendingIntent contentIntent = null;
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
                contentIntent = PendingIntent.getActivity(
                        context, id, launch,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
                );
            }
            Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                    ? new Notification.Builder(context, CHANNEL_ID)
                    : new Notification.Builder(context);
            builder.setSmallIcon(context.getApplicationInfo().icon)
                    .setContentTitle(title == null ? "" : title)
                    .setContentText(body == null ? "" : body)
                    .setAutoCancel(true);
            if (contentIntent != null) {
                builder.setContentIntent(contentIntent);
            }
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) {
                nm.notify(id, builder.build());
            }
        }
    }
}
