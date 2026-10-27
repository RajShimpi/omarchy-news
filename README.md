# Headlines

The latest Google News headlines for the topics and searches you choose, in
an Omarchy bar panel. A notification arrives when new stories appear, and an
optional digest once a day.

Plugin id: `techspawn.news`

## What it does

- **Bar:** a newspaper icon. A small count shows how many new headlines
  arrived since you last opened the panel. Click it to open the panel.
- **Panel:** headlines grouped by topic, newest first, with the source and
  how long ago each was published. Pick a topic at the top to see all of
  its headlines. A dot marks the ones you have not opened yet. It is in the
  accent colour when the story came in since your last look. Click a
  headline to read it in your browser.
- **Searches:** add any words, such as a company or a technology, next to
  Google's topic sections. Google's search is loose, so only stories with
  your words in the headline are kept. Whole words only: `AI` does not match
  "Taiwan". `"exact phrases"`, `OR` and `-word` work too.
- **One copy of each story:** when several outlets run the same story, you
  see it once.

### Notifications

Every 15 minutes (`everyMinutes`) it fetches the feeds. When headlines
appear that it has not seen before, you get **one** notification:

- one new story: the headline itself. Click it to open the story.
- several: "5 new headlines" with the first three. Click it to open the
  panel.

Searches come first. It stays quiet:

- on the first run, and for a topic you have just added. Those headlines
  are taken in silently, so you never get a flood.
- for stories published more than 6 hours ago that only now show up in a
  feed.
- during quiet hours (22:00 to 08:00 by default).
- while a window title shows you are in a meeting (Teams, Zoom, Google
  Meet, Slack huddles, screen sharing).
- after `maxPerHour` notifications in the last hour.
- when Do Not Disturb is on (Super + Ctrl + Comma).

Headlines held back are not sent later. They wait in the panel as unread.

The **daily digest** sends the top `count` headlines once a day at `time`,
or at the first check after that if the laptop was asleep. It waits until
the headlines are fresh and the meeting is over. On the day you install the
plugin, the first digest comes the next day.

## Install

```bash
omarchy plugin add https://github.com/RajShimpi/omarchy-news
omarchy plugin enable techspawn.news
omarchy bar put techspawn.news
```

The last line adds the bar widget. Without it you still get the
notifications and the digest.

You can also use **Install plugin** in the Omarchy menu with the repository URL.

## Remove

```bash
omarchy plugin remove techspawn.news
```

To clear what it left behind (cached headlines, what you have seen and
opened, and your settings):

```bash
rm -f ~/.cache/omarchy/news.json ~/.cache/omarchy/news.lock ~/.cache/omarchy/news-read.lock \
      ~/.local/state/omarchy/news-seen.json ~/.local/state/omarchy/news-read.json \
      ~/.config/omarchy/news.json
```

## Settings

Click the pencil in the panel. The first time, this creates
`~/.config/omarchy/news.json` with the defaults and opens it in your editor.
The plugin never writes that file otherwise. Missing keys use these defaults,
and changes apply within a minute:

```json
{
  "topics": ["TECHNOLOGY", "BUSINESS"],
  "searches": [],
  "region": "US",
  "language": "en",
  "everyMinutes": 15,
  "notify": true,
  "notifySearchesOnly": false,
  "maxPerHour": 3,
  "quietHours": "22:00-08:00",
  "quietWhenBusy": true,
  "digest": true,
  "time": "09:00",
  "count": 5,
  "perTopic": 12,
  "maxAgeHours": 48
}
```

| Key | Meaning |
| --- | --- |
| `topics` | Google News sections: `WORLD`, `NATION`, `BUSINESS`, `TECHNOLOGY`, `ENTERTAINMENT`, `SPORTS`, `SCIENCE`, `HEALTH`. Any other word is searched for instead. |
| `searches` | Words or phrases to follow, e.g. `"Linux"`, `"\"open source\" -crypto"`. |
| `region` | Two-letter country code for the edition, e.g. `"US"`, `"GB"`, `"IN"`, `"DE"`. |
| `language` | Language code, e.g. `"en"`, `"de"`, `"fr"`. Use one Google News offers for that region. |
| `everyMinutes` | How often to check, in minutes (at least 5). |
| `notify` | Notify about new headlines at all. |
| `notifySearchesOnly` | Only notify about stories from your `searches`. Topic headlines still show in the panel. |
| `maxPerHour` | At most this many notifications in any hour. `0` turns them off. |
| `quietHours` | `"HH:MM-HH:MM"` with no notifications, overnight ranges included. `""` turns it off. The digest is not affected. |
| `quietWhenBusy` | Hold notifications and the digest while you are in a meeting. |
| `digest` | Send the daily digest. |
| `time` | When the digest is due, `"HH:MM"` in local time. |
| `count` | Headlines in the digest (1 to 10). |
| `perTopic` | Headlines kept per topic or search (1 to 50). |
| `maxAgeHours` | Leave out stories older than this (6 to 168). |

The first release used the same file with `time`, `count`, `topics`,
`searches` and `region`. Those keep working. That release defaulted to
region `IN`. The default is now `US`; set `"region"` to keep another
edition.

### Keyboard

When the panel is open:

- `j` / `k` or Down / Up move between headlines
- `Enter` opens the selected headline
- `h` / `l` or Left / Right switch topics
- `r` refreshes now
- `m` marks everything read
- `Esc` closes the panel

## How it works and dependencies

- `scripts/news` is a Python 3 script that uses only the standard library,
  so nothing extra needs installing. It also uses `omarchy-notification-send`,
  `omarchy-shell`, `omarchy-launch-editor`, `hyprctl` and `xdg-open`, which
  Omarchy already provides.
- `Service.qml` runs `scripts/news auto` every minute. That fetches when
  `everyMinutes` have passed and is the only part that sends notifications.
  The bar widget runs once per monitor, so it only reads the files below
  and fetches when you press `r` or open a stale list. A file lock keeps
  fetches from overlapping.
- Files:
  - `~/.cache/omarchy/news.json`: the headlines, newest first
    (`{"at", "date", "items": [{"title", "source", "url", "at", "topic", ...}]}`).
    Other tools can read it, or run `scripts/news fetch`.
  - `~/.local/state/omarchy/news-seen.json`: headlines already seen, kept
    for 7 days, plus the alert and digest bookkeeping.
  - `~/.local/state/omarchy/news-read.json`: headlines you opened and when
    you last looked at the panel.
- When it can't reach Google News, it keeps the last headlines, says so in
  the panel and tries again after 2, 4 and 8 minutes, then at the normal rate.
- `scripts/news status` prints what it knows: cache age, whether a fetch is
  due, quiet hours, alerts in the last hour, and the digest.
- `OMARCHY_NO_NOTIFY=1 scripts/news poll` fetches and prints the
  notification it would send, instead of sending it.

### Network and privacy

It makes plain HTTPS GET requests to Google News RSS, nothing else:

- `https://news.google.com/rss/headlines/section/topic/<TOPIC>?hl=…&gl=…&ceid=…`
- `https://news.google.com/rss/search?q=<your search>&hl=…&gl=…&ceid=…`

Your topics and searches are in those URLs. Nothing else about you is sent:
no account, no key, no cookies, no tracking. Headlines open through Google
News links in your own browser. Google News may change these feeds without
notice.

## License

MIT. See [LICENSE](LICENSE). Not affiliated with Google.
