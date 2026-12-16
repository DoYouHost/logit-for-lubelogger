/// The feed of this application, on the host that serves the DoYouHost apps.
/// `<base>/<app>/feed.json`, signed by the keys in `news_keys.dart`. The id is the
/// `app` of the publisher's `app.json` for this application, and the two have to
/// agree: a feed signed for another id is refused.
const newsAppId = 'logit-for-lubelogger';
final newsBase = Uri.parse('https://news.doyouhost.dev');

/// The only name the application gives the host. A library's default agent is
/// refused by Cloudflare, and a version in it would tell the host more than the
/// feed needs: the version is applied here, on the phone.
const newsUserAgent = 'logit-for-lubelogger';

/// Hosts a post of the feed may link to; a subdomain of one is allowed too.
const newsLinkHosts = {
  'github.com',
  'lubelogger.com',
  'play.google.com',
  'doyouhost.dev',
};
