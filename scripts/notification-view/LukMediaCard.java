package com.ryanheise.audioservice;

import android.content.Context;
import android.graphics.Bitmap;
import android.os.Build;
import android.support.v4.media.MediaDescriptionCompat;
import android.text.TextUtils;
import android.view.View;
import android.widget.RemoteViews;

import androidx.core.app.NotificationCompat;
import androidx.core.graphics.drawable.IconCompat;

import java.util.List;

final class LukMediaCard {
    static void apply(Context context, NotificationCompat.Builder builder,
                      MediaDescriptionCompat song, List<NotificationCompat.Action> actions,
                      int[] indices) {
        if (Build.VERSION.SDK_INT >= 31 || indices.length != 3 || TextUtils.isEmpty(song.getTitle())) {
            return;
        }
        RemoteViews card = new RemoteViews(context.getPackageName(), R.layout.luk_media_compact);
        int[] buttons = {R.id.luk_media_previous, R.id.luk_media_toggle, R.id.luk_media_next};
        for (int i = 0; i < buttons.length; i++) {
            int index = indices[i];
            if (index < 0 || index >= actions.size()) return;
            NotificationCompat.Action action = actions.get(index);
            IconCompat icon = action.getIconCompat();
            if (action.getActionIntent() == null || icon == null
                    || icon.getType() != IconCompat.TYPE_RESOURCE || icon.getResId() == 0) return;
            card.setImageViewResource(buttons[i], icon.getResId());
            card.setContentDescription(buttons[i], action.getTitle());
            card.setOnClickPendingIntent(buttons[i], action.getActionIntent());
        }
        Bitmap art = song.getIconBitmap();
        card.setViewVisibility(R.id.luk_media_art, art == null ? View.GONE : View.VISIBLE);
        card.setImageViewBitmap(R.id.luk_media_art, art);
        card.setTextViewText(R.id.luk_media_title, song.getTitle());
        card.setViewVisibility(R.id.luk_media_artist,
                TextUtils.isEmpty(song.getSubtitle()) ? View.GONE : View.VISIBLE);
        card.setTextViewText(R.id.luk_media_artist, song.getSubtitle());
        builder.setCustomContentView(card);
    }
}
