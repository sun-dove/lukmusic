package com.ryanheise.audioservice;

import android.content.Context;
import android.graphics.Bitmap;
import android.os.Build;
import android.support.v4.media.MediaDescriptionCompat;
import android.text.TextUtils;
import android.view.View;
import android.widget.RemoteViews;

import androidx.core.app.NotificationCompat;
import androidx.media.app.NotificationCompat.DecoratedMediaCustomViewStyle;
import androidx.media.app.NotificationCompat.MediaStyle;

final class LukMediaCard {
    static MediaStyle style(Context context, NotificationCompat.Builder builder,
                            MediaDescriptionCompat song) {
        if (Build.VERSION.SDK_INT < 24 || Build.VERSION.SDK_INT >= 31
                || song == null || TextUtils.isEmpty(song.getTitle())) {
            return new MediaStyle();
        }
        RemoteViews card = new RemoteViews(context.getPackageName(), R.layout.luk_media_compact);
        Bitmap art = song.getIconBitmap();
        card.setViewVisibility(R.id.luk_media_art, art == null ? View.GONE : View.VISIBLE);
        card.setImageViewBitmap(R.id.luk_media_art, art);
        card.setTextViewText(R.id.luk_media_title, song.getTitle());
        card.setViewVisibility(R.id.luk_media_artist,
                TextUtils.isEmpty(song.getSubtitle()) ? View.GONE : View.VISIBLE);
        card.setTextViewText(R.id.luk_media_artist, song.getSubtitle());
        builder.setCustomContentView(card);
        builder.setCustomBigContentView(card);
        return new DecoratedMediaCustomViewStyle();
    }
}
