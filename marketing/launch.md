# Launch plan: San Francisco, Seattle, New York

One city at a time, about a week apart, so each launch gets your full attention for its first 48 hours
(answering every comment, fixing what breaks) before the next one starts.

| City | Launch week | Angle | Testers |
| --- | --- | --- | --- |
| San Francisco | week 1 | The app is named after the 37 Corbett; Muni regulars, BART, the ferries | 3 |
| Seattle | week 2 | The bus app that, sorry, also does ferries; widgets OneBusAway doesn't have | 1 |
| New York | week 3 | PATH riders deserve better than the official app; subway and buses too | 1–2 |

Status: `[ ]` to do, `[~]` in progress, `[x]` done.

## Before any city launches

- [~] **Ratings prompt.** In the code (`RatingPrompt` in App/Bus37App.swift): on the fifth day the app is opened
      with a favorite kept, two seconds after that favorite's times come in, once per version. Needs a 1.2
      release, so this one gates the timeline: 1.2 (build 20) is committed; archive and submit.
- [ ] **Promo codes.** App Store Connect → the app → Promo Codes: 100 per version. Use them for testers'
      friends and to answer "$0.99? no thanks" in threads (offer ~20 per post, by DM).
- [ ] **Campaign links**, so you can see which post sold what (App Analytics → Sources → Campaigns):
      `https://apps.apple.com/app/apple-store/id6825789256?pt=<provider-id>&ct=reddit-sf` and so on, one `ct`
      per post. Your provider ID is in App Analytics' campaign link generator.
- [ ] **Custom product pages**, one per city (App Store Connect → Custom Product Pages), with that city's
      screenshots first: Muni and the 37 for SF; a bus plus the ferry for Seattle; PATH and the subway for NYC.
      Each gets its own URL; use it in that city's posts.
- [ ] **A 20–30 second screen recording**: lock screen → glance → open → the map with the actual bus coming.
      Reddit and Bluesky posts with video do much better than links. Shoot one per city (its own stops).
- [ ] **Testers**: ask each for an honest rating and review in the first days of their city's launch, and
      for a screenshot of their real Lock Screen with the widget (with permission to post it). Don't ask them
      to upvote or to comment as if they were strangers: Reddit bans vote coordination, and a thread that
      smells of it sinks.
- [ ] **Press page**: a short /press on the site with the icon, screenshots, the recording, two sentences
      on what it is, and your contact. Journalists won't ask for it twice.

## San Francisco (week 1)

Posts: [sf.md](sf.md)

- [ ] Read the sidebar rules of r/sanfrancisco and r/bayarea; message the mods before posting if self-promotion
      needs approval
- [ ] r/sanfrancisco post (weekday, 8–9 AM Pacific)
- [ ] r/bayarea post, two days later, reworded (not a crosspost)
- [ ] Muni Diaries (munidiaries.com): they collect Muni stories; the 37 name story is made for them
- [ ] SFist / Hoodline tip email, after the Reddit post has some traction to point at
- [ ] Bluesky/Mastodon post with the recording; tag local transit accounts if they're active

## Seattle (week 2)

Posts: [seattle.md](seattle.md)

Careful with two things here. **Ferries:** ferryappapp.com keeps a mocking list of the 27 ferry apps people
have posted, most to Reddit, so lead with buses and Link, and treat the ferries as the joke. **OneBusAway:** the
app's Seattle times come from OneBusAway Puget Sound's API, so compare on the widgets and the map, never on the
data, and don't trash it.

- [ ] Check the rules of r/Seattle and r/SeattleWA
- [ ] r/Seattle post
- [ ] r/SeattleWA post, reworded, a day or two later
- [ ] Submit to ferryappapp.com (submissions@ferryappapp.com), self-aware; the draft is in seattle.md.
      Being on their list in good humor beats being found and roasted
- [ ] The Urbanist / Seattle Transit Blog tip, if the Reddit post does well

## New York (week 3)

Posts: [nyc.md](nyc.md)

The opening is PATH: the official app is bad, and the people who ride it every day are in Jersey City and
Hoboken. One thing to keep in mind: the RidePATH feed isn't a published developer service (see
AppStore/listing.md), so a loud "better than the Port Authority's app" headline is more likely to get their
attention. Say what the app does, not what theirs doesn't.

- [ ] Check the rules of r/jerseycity, r/Hoboken and r/nyc
- [ ] r/jerseycity post (PATH first)
- [ ] r/Hoboken post, reworded
- [ ] r/nyc post (subway and buses first, PATH as one line)
- [ ] Hoboken Girl / Jersey Digs tip, if the posts do well

## After each launch

- [ ] Answer every comment for the first 48 hours, bug reports first, and thank people who complain
- [ ] Note feature requests here, by city
- [ ] Check App Analytics a week later: impressions → page views → downloads per campaign link
- [ ] Reply to every App Store review

## Feature requests and feedback

| Date | City | From | What | Status |
| --- | --- | --- | --- | --- |
