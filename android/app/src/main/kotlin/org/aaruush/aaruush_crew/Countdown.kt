package org.aaruush.aaruush_crew

import android.app.ActivityManager
import android.app.ActivityManager.RunningAppProcessInfo
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationCompat.ProgressStyle
import androidx.core.app.NotificationManagerCompat
import androidx.core.graphics.drawable.IconCompat
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

private const val WAKE = "crew.WAKE" // a countdown starts, turns into "started", or ends
private const val STEP = "crew.STEP" // move the bar along
private const val HIDE = "crew.HIDE"
private const val COUNTDOWN = "countdown"
private const val NEWS = "news"
private const val MINUTE = 60_000L
private const val AFTER_START = 10 * MINUTE // latecomers still get the place and the joining link

/**
 * Meeting countdowns and news, with the app closed.
 *
 * The app hands over what is coming up ([sync]). From then on this runs by itself: an exact alarm puts the countdown
 * in the notification shade at the chosen time, the system draws the ticking clock, and a check every 15 minutes or so
 * asks the server what is new. That check uses a key that can only read news (register_device in the database), never the login.
 */
object Crew {
    private class Meeting(j: JSONObject) {
        val id: String = j.getString("id")
        val title: String = j.getString("title")
        val team: String = j.getString("team")
        val where: String = j.optString("where")
        val link: Uri? = if (j.isNull("link")) null else Uri.parse(j.getString("link")).takeIf { it.scheme == "https" || it.scheme == "http" }
        val starts = j.getLong("starts")
        val ends = j.getLong("ends")
        val bring = j.getJSONArray("bring").let { a -> List(a.length()) { a.getString(it) } }
        val until = minOf(starts + AFTER_START, ends)
        val key = "$id@$starts" // a meeting that moves counts as a new one, so hiding it does not hide the new time
    }

    private fun prefs(c: Context) = c.getSharedPreferences("crew", Context.MODE_PRIVATE)
    private fun state(c: Context) = prefs(c).getString("state", null)?.let(::JSONObject)
    private fun shade(c: Context) = NotificationManagerCompat.from(c)
    /** The app is open in front of the person, or just about to be, so it shows things itself. */
    private fun onScreen() = RunningAppProcessInfo().also(ActivityManager::getMyMemoryState).importance == RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    private fun hidden(c: Context): Set<String> = prefs(c).getStringSet("hidden", null) ?: emptySet()

    // ───────── from the app ─────────
    @Synchronized fun sync(c: Context, json: String) {
        prefs(c).edit().putString("state", json).apply()
        // Read in the app, so it can leave the shade too.
        if (JSONObject(json).optInt("unread") == 0) posted(c, NEWS).forEach { shade(c).cancel(NEWS, it) }
        plan(c)
        val jobs = c.getSystemService(JobScheduler::class.java)
        if (jobs.getPendingJob(1) == null) {
            jobs.schedule(JobInfo.Builder(1, ComponentName(c, NewsJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPeriodic(15 * MINUTE).setPersisted(true).build())
        }
    }

    /** Signed out: forget everything and fall silent. */
    @Synchronized fun clear(c: Context) {
        prefs(c).edit().clear().apply()
        shade(c).cancelAll()
        alarm(c, WAKE, null)
        alarm(c, STEP, null)
        c.getSystemService(JobScheduler::class.java).cancel(1)
    }

    // ───────── countdowns ─────────
    /** Puts up, updates or takes down countdowns to match this moment, then sets the alarm for the next change. */
    @Synchronized fun plan(c: Context) {
        val s = state(c) ?: return
        val lead = s.optLong("lead", 30) * MINUTE
        val now = System.currentTimeMillis()
        val all = s.getJSONArray("meetings").let { a -> List(a.length()) { Meeting(a.getJSONObject(it)) } }.filter { it.until > now }
        val hidden = hidden(c).intersect(all.map { it.key }.toSet())
        prefs(c).edit().putStringSet("hidden", hidden).apply()

        val coming = if (lead == 0L) emptyList() else all.filter { it.key !in hidden }
        val due = coming.filter { now >= it.starts - lead }
        due.forEach { show(c, it, lead, now) }
        (posted(c, COUNTDOWN) - due.map { it.id.hashCode() }.toSet()).forEach { shade(c).cancel(COUNTDOWN, it) }

        alarm(c, WAKE, coming.map { if (now < it.starts - lead) it.starts - lead else if (now < it.starts) it.starts else it.until }.minOrNull())
        // The bar moves only while the phone is awake: this alarm waits for the screen instead of waking it.
        alarm(c, STEP, if (due.any { now < it.starts }) now + maxOf(lead / 60, 15_000) else null)
    }

    fun hide(c: Context, key: String) {
        prefs(c).edit().putStringSet("hidden", hidden(c) + key).apply()
        plan(c)
    }

    private fun show(c: Context, m: Meeting, lead: Long, now: Long) {
        val started = now >= m.starts
        val time = SimpleDateFormat("h:mm a", Locale.ENGLISH).format(Date(m.starts)) // as the app writes it
        val whereAndWhen = (if (started) "Started at $time" else time) + if (m.where.isBlank()) "" else ", ${m.where}"
        // Android gives the main text two lines, so it goes to what to bring, and time and place move up beside the title.
        val bring = m.bring.isNotEmpty()
        val text = if (bring) m.bring.joinToString(prefix = "Bring: ") else whereAndWhen
        val hide = broadcast(c, HIDE, m.key)
        val b = builder(c, COUNTDOWN, m.title, text, "meeting", m.id)
            .setSubText(if (bring) whereAndWhen else m.team)
            .setGroup(m.id) // on its own, or older Androids fold it into a bundle with the news and the bar is gone
            .setCategory(NotificationCompat.CATEGORY_EVENT)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(onScreen()) // already looking at it
            .setRequestPromotedOngoing(true) // the status bar chip, where the phone has one
            .setWhen(m.starts).setShowWhen(true)
            .setUsesChronometer(true).setChronometerCountDown(!started)
            .setTimeoutAfter(m.until - now)
            .setDeleteIntent(hide)
        if (m.link != null) {
            val join = Intent(Intent.ACTION_VIEW, m.link).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            b.addAction(0, "Join", PendingIntent.getActivity(c, m.id.hashCode(), join, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        b.addAction(0, "Hide", hide)

        // The wait as a bar that goes from dusk to daylight, one shade for each part.
        val total = (lead / 1000).toInt()
        val done = ((now - m.starts + lead) / 1000).toInt().coerceIn(0, total)
        if (Build.VERSION.SDK_INT >= 36) {
            val dark = c.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
            val sky = if (dark) SKY else SKY_ON_LIGHT
            val shades = when (lead / MINUTE) { 60L -> sky; 10L -> listOf(sky[1], sky[3]); else -> sky.drop(1) }
            b.setStyle(ProgressStyle()
                .setProgressSegments(shades.map { ProgressStyle.Segment(total / shades.size).setColor(it) })
                .setProgress(done)
                .setProgressTrackerIcon(IconCompat.createWithResource(c, R.drawable.sun)))
        } else {
            b.setStyle(NotificationCompat.BigTextStyle().bigText(text)).setProgress(total, done, false)
        }
        post(c, COUNTDOWN, m.id.hashCode(), b.build())
    }

    // ───────── news ─────────
    /** Asks the server what is new. False if it could not be reached. Never call this on the main thread. */
    fun check(c: Context): Boolean {
        val s = state(c) ?: return true
        val token = s.optString("token").takeIf { !s.isNull("token") && it.isNotEmpty() } ?: return true
        val answer = try {
            val ask = JSONObject().put("p_token", token).put("p_since", s.getLong("lastNote")).toString()
            (URL(s.getString("url") + "/rest/v1/rpc/news").openConnection() as HttpURLConnection).run {
                connectTimeout = 4000
                readTimeout = 4000
                doOutput = true
                setRequestProperty("apikey", s.getString("key"))
                setRequestProperty("Content-Type", "application/json")
                outputStream.use { it.write(ask.toByteArray()) }
                if (responseCode != 200) return false
                inputStream.bufferedReader().use { it.readText() }.trim()
            }
        } catch (_: java.io.IOException) {
            return false
        }
        // The server no longer knows this phone: the password was changed, or the account is gone.
        if (answer == "null") { clear(c); return true }
        return try {
            take(c, token, JSONObject(answer))
            true
        } catch (_: JSONException) {
            false // a Wi-Fi sign-in page, say
        }
    }

    @Synchronized private fun take(c: Context, token: String, r: JSONObject) {
        val s = state(c) ?: return
        if (s.optString("token") != token) return // signed out, or someone else in, while this was on its way
        val since = s.getLong("lastNote")
        s.put("meetings", r.getJSONArray("meetings")).put("lastNote", maxOf(since, r.getLong("last")))
        prefs(c).edit().putString("state", s.toString()).apply()
        if (!onScreen()) news(c, r.getJSONArray("notes"), since)
        plan(c)
    }

    private fun news(c: Context, notes: JSONArray, since: Long) {
        val fresh = List(notes.length()) { notes.getJSONObject(it) }.filter { it.getLong("id") > since }
        for (n in fresh) {
            val body = n.optString("body")
            post(c, NEWS, n.getLong("id").toInt(), builder(c, NEWS, n.getString("title"), body, n.getString("kind"), n.optString("ref"))
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setWhen(n.getLong("at")).setShowWhen(true)
                .setAutoCancel(true)
                .setSilent(n !== fresh.last()) // one sound for the lot
                .build())
        }
    }

    // ───────── plumbing ─────────
    private val SKY = listOf(0xFFB3360E, 0xFFF26722, 0xFFFF9A1F, 0xFFFFC21A).map { it.toInt() }
    private val SKY_ON_LIGHT = listOf(0xFF6B1A07, 0xFF9C2E0C, 0xFFC4420F, 0xFFE85A14).map { it.toInt() } // Android turns yellow to olive here

    private fun builder(c: Context, channel: String, title: String, text: String, kind: String, ref: String): NotificationCompat.Builder {
        shade(c).createNotificationChannelsCompat(listOf(
            NotificationChannelCompat.Builder(COUNTDOWN, NotificationManagerCompat.IMPORTANCE_HIGH).setName("Meeting countdown")
                .setDescription("How long until a meeting starts, where it is and what to bring").build(),
            NotificationChannelCompat.Builder(NEWS, NotificationManagerCompat.IMPORTANCE_DEFAULT).setName("Meetings, tasks and passes")
                .setDescription("When something new needs you").build()))
        // The action makes each intent distinct. Android ignores extras when it compares them.
        val open = Intent(c, MainActivity::class.java).setAction("$kind:$ref").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return NotificationCompat.Builder(c, channel)
            .setSmallIcon(R.drawable.ic_sun)
            .setColor(SKY[1])
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
    }

    private fun post(c: Context, tag: String, id: Int, n: Notification) {
        try {
            shade(c).notify(tag, id, n)
        } catch (_: SecurityException) {
            // Notifications are off for this app. It says so on its first page.
        }
    }

    private fun posted(c: Context, tag: String) =
        c.getSystemService(NotificationManager::class.java).activeNotifications.filter { it.tag == tag }.map { it.id }

    private fun broadcast(c: Context, action: String, key: String? = null): PendingIntent =
        PendingIntent.getBroadcast(c, key.hashCode(), Intent(c, Wake::class.java).setAction(action).putExtra("key", key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun alarm(c: Context, action: String, at: Long?) {
        val alarms = c.getSystemService(AlarmManager::class.java)
        val then = broadcast(c, action)
        if (at == null) return alarms.cancel(then)
        val exact = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
        when {
            action == STEP -> if (exact) alarms.setExact(AlarmManager.RTC, at, then) else alarms.set(AlarmManager.RTC, at, then)
            exact -> alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, then)
            else -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, then)
        }
    }

    /** What a tapped notification is about, or null for an ordinary launch or a return from the recent apps list. */
    fun target(i: Intent): Map<String, String>? {
        if (i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val m = Regex("(meeting|task|request|team):([0-9a-f-]{36})").matchEntire(i.action ?: "") ?: return null
        return mapOf("kind" to m.groupValues[1], "ref" to m.groupValues[2])
    }
}

/** Alarms, the Hide button, and anything that upsets alarms: a restart, an update, a changed clock. */
class Wake : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        when (i.action) {
            HIDE -> i.getStringExtra("key")?.let { Crew.hide(c, it) }
            WAKE -> {
                // Make sure the meeting still stands before announcing it, but never be late because the network is.
                val app = c.applicationContext
                val pending = goAsync()
                thread {
                    thread { Crew.check(app) }.join(5000)
                    Crew.plan(app)
                    pending.finish()
                }
            }
            else -> Crew.plan(c)
        }
    }
}

class NewsJob : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        thread { jobFinished(p, !Crew.check(applicationContext)) }
        return true
    }
    override fun onStopJob(p: JobParameters) = true
}
